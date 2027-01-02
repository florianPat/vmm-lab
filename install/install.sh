#!/bin/bash
# Usage: install.sh [--profile NAME] [--cpus N] [--memory GiB] [--disk GiB] [--no-activate] [--no-autostart]
# Installs the patched krun stack into ~/.krun-lab and creates or updates a Colima profile (default: krun) on it.
# Safe to run again. Needs no sudo and leaves Homebrew, Docker Desktop and other Colima profiles alone.
# Exit codes: 2 nothing changed, 3 copying, 4 VM start, 5 guest provisioning, 6 verification or autostart failed.
set -euo pipefail
bundle=$(cd "$(dirname "$0")" && pwd)
prefix=$HOME/.krun-lab
profile=krun cpus=$(sysctl -n hw.ncpu) disk=100 activate=true autostart=true
# Half the Mac's memory, 4 to 16 GiB: the guest page cache grows to the VM size and is given back only slowly.
half=$(($(sysctl -n hw.memsize) / 2 ** 31))
memory=$((half < 4 ? 4 : half > 16 ? 16 : half))
given=() # resource and activation options from the command line

die() { echo "error: $*" >&2; exit 1; }
stage=2
trap 'rc=$?; ((rc == 0)) || exit "$stage"' EXIT

while (($#)); do
  case $1 in
    --profile) profile=${2:?--profile needs a name}; shift 2 ;;
    --cpus) cpus=${2:?--cpus needs a number}; given+=(--cpus "$cpus"); shift 2 ;;
    --memory) memory=${2:?--memory needs GiB}; given+=(--memory "$memory"); shift 2 ;;
    --disk) disk=${2:?--disk needs GiB}; given+=(--disk "$disk"); shift 2 ;;
    --no-activate) activate=false; given+=(--activate=false); shift ;;
    --no-autostart) autostart=false; shift ;;
    -h | --help) sed -n '2,4s/^# \{0,1\}//p' "$0"; exit 0 ;;
    *) die "unknown option $1 (see --help)" ;;
  esac
done

ctx=colima-$profile
sock=$prefix/home/$profile/docker.sock
kc=$prefix/bin/krun-colima

echo "== checks"
[[ $(uname -s) == Darwin && $(sysctl -n hw.optional.arm64 2>/dev/null) == 1 ]] || die "needs macOS on Apple Silicon"
[[ $(printf '27.3\n%s\n' "$(sw_vers -productVersion)" | sort -V | head -1) == 27.3 ]] || die "needs macOS 27.3 or newer"
[[ $profile =~ ^[a-z0-9][a-z0-9-]*$ && $profile != default && $profile != colima ]] || die "invalid profile name: $profile"
command -v docker >/dev/null || die "docker CLI not found (it comes with Docker Desktop, or: brew install docker)"
free=$(df -g "$HOME" | awk 'NR == 2 { print $4 }')
# A re-run on an existing profile needs no new space; its data disk already counts against the free space.
[[ -e $prefix/home/$profile/colima.yaml ]] || ((free >= 15)) || die "needs 15 GiB free in $HOME, found $free GiB"
[[ -e $HOME/.colima/$profile ]] && die "a Homebrew Colima profile named $profile exists; choose another --profile"
if host=$(docker context inspect "$ctx" --format '{{.Endpoints.docker.Host}}' 2>/dev/null); then
  [[ $host == "unix://$sock" ]] || die "docker context $ctx already points to $host; choose another --profile"
fi
prev=$(docker context show 2>/dev/null || true) # krun-unconfigure switches back to it
((free >= 3)) || die "needs 3 GiB free in $HOME, found $free GiB"
echo "ok ($free GiB free)"

echo "== installing into $prefix"
put() { # <src> <dst>
  cmp -s "$1" "$2" && return 0
  mkdir -p "$(dirname "$2")"
  # Always a new file: a signed binary overwritten in place gets the next process that loads it killed.
  cp -p "$1" "$2.new" && mv -f "$2.new" "$2"
  # Host helpers (bin/) need no restart, and provision.sh applies guest/ itself.
  case $2 in "$prefix"/lib/* | "$prefix"/libexec/* | "$prefix"/lima/* | "$prefix"/share/*) changed=true ;; esac
}
stage=3
mkdir -p "$prefix"
for f in README.md lab-notes.md uninstall.sh; do put "$bundle/$f" "$prefix/$f"; done
changed=false
# Left by a run that stopped half way: the files are new, but the VM may still run the old ones.
unfinished=$prefix/.unfinished-$profile
[[ -e $unfinished ]] && changed=true
touch "$unfinished"
while IFS= read -r f; do
  put "$bundle/payload/$f" "$prefix/$f"
done < <(cd "$bundle/payload" && find . -type f | sed 's|^\./||')
# Files from a downloaded tarball carry the quarantine flag, which stops unsigned binaries from starting.
xattr -dr com.apple.quarantine "$prefix/bin" "$prefix/libexec" "$prefix/lib" "$prefix/lima" 2>/dev/null || true
codesign --verify "$prefix/lib/libkrun.1.dylib" || die "libkrun signature broken"
codesign --verify "$prefix/libexec/krunkit-bin" || die "krunkit signature broken"
if $changed; then echo "VM files updated"; else echo "VM files unchanged"; fi
# After Docker Desktop is uninstalled, docker finds neither its plugins nor its login helper.
"$prefix/bin/krun-docker-tools" --repair || echo "note  docker's settings could not be checked"
cd "$prefix"

# Colima saves start options in the profile (--activate=false too), so a profile that exists gets only the
# options given on this command line, and later restarts none.
if [[ -e $prefix/home/$profile/colima.yaml ]]; then
  first=(${given[@]+"${given[@]}"})
else
  first=(--vm-type krunkit --ssh-agent --mount-type virtiofs --cpus "$cpus" --memory "$memory" --disk "$disk" --ssh-config=false
    --activate="$activate")
fi
# Docker Desktop's shared directories, but from /Volumes only APFS volumes on the internal disk: libkrun could mix up
# files after a removable disk was swapped. A mount list somebody has changed stays as it is.
shared=("$HOME" /private/tmp /private/var/folders)
volumes=()
while IFS= read -r v; do
  if [[ $v == *[[:space:],:]* ]]; then
    echo "note  $v is not shared with the VM: Colima takes no spaces, commas or colons in shared paths"
  elif [[ $HOME/ != "$v"/* ]]; then
    volumes+=("$v")
  fi
done < <("$prefix/bin/krun-volumes")
mounted=$(sed -n '/^mounts:/,/^[^ ]/s/^  - location: //p' "$prefix/home/$profile/colima.yaml" 2>/dev/null || true)
if [[ -z $mounted ]] || { [[ $mounted == "$(printf '%s\n' "${shared[@]}")" ]] && ((${#volumes[@]})); }; then
  for d in "${shared[@]}" ${volumes[@]+"${volumes[@]}"}; do first+=(--mount "$d:w"); done
fi
start() {
  "$kc" start -p "$profile" ${first[@]+"${first[@]}"}
  first=()
}
echo "== colima profile $profile"
stage=4
if "$kc" status -p "$profile" >/dev/null 2>&1; then
  if $changed || ((${#first[@]})); then
    echo "restarting to load the new files or options"
    "$kc" stop -p "$profile"
    start
  else
    echo "already running"
  fi
else
  start
fi
if [[ ! -e $prefix/home/$profile/previous-context && -n $prev && $prev != "$ctx" ]]; then
  echo "$prev" >"$prefix/home/$profile/previous-context"
fi

# Docker Desktop's build cache limit, and more, smaller networks than Docker's ~31 default ones so that many
# Compose or Lando projects can run at once. Only an unchanged docker section is replaced.
yaml=$prefix/home/$profile/colima.yaml
daemon=false
if grep -qx 'docker: {}' "$yaml"; then
  perl -pi -e 's|^docker: \{\}$|docker:\n  userland-proxy: false\n  builder:\n    gc:\n      defaultKeepStorage: 20GB\n      enabled: true\n  default-address-pools:\n    - base: 172.16.0.0/12\n      size: 24|' "$yaml"
  daemon=true
# The section earlier bundles wrote.
elif grep -q '^ *- base: 172.16.0.0/12$' "$yaml" && ! grep -q '^ *userland-proxy:' "$yaml"; then
  perl -0pi -e 's|^docker:\n( +)|docker:\n$1userland-proxy: false\n$1|m' "$yaml"
  daemon=true
fi

echo "== guest provisioning"
stage=5
kernel=$(awk '$1 == "kernel" { print $2 }' "$bundle/MANIFEST")
"$kc" ssh -p "$profile" -- sudo bash "$prefix/guest/provision.sh" "$kernel" 2>&1 | tee "$prefix/provision.log" ||
  die "guest provisioning failed, see $prefix/provision.log"
result=$(tail -1 "$prefix/provision.log")
[[ $result == "result "* ]] || die "guest provisioning failed, see $prefix/provision.log"
kernel=${result#*kernel=} && kernel=${kernel%% *}
if [[ $result == *reboot=1 ]] || $daemon; then
  echo "== restarting the VM into $kernel"
  stage=4
  "$kc" stop -p "$profile"
  start
fi

echo "== verification"
stage=6
fail=0
g() { "$kc" ssh -p "$profile" -- "$@" 2>/dev/null || true; }
check() { # <label> <expected> <actual>
  if [[ $3 == "$2" ]]; then echo "ok    $1: $3"; else echo "FAIL  $1: '$3', expected '$2'"; fail=1; fi
}
check "guest kernel" "$kernel" "$(g uname -r)"
check "virtiofs poll_us" 50 "$(g cat /sys/module/virtiofs/parameters/poll_us)"
[[ $(g cat /sys/devices/system/cpu/cpuidle/current_driver) == krun_idle ]] && echo "ok    krun_idle" ||
  echo "note  krun_idle does not fit kernel $kernel; small writes with fsync are slower"
check "notify agent" active "$(g systemctl is-active krun-notify-agent)"
check "notify agent connected (vsock 1030)" yes "$(g sh -c 'ss -H --vsock state established | grep -q ":1030" && echo yes')"
check "Docker has its own mount namespace" yes "$(g sudo sh -c 'n() { readlink "/proc/$(systemctl show -p MainPID --value $1)/ns/mnt"; }; [ "$(n docker)" = "$(n containerd)" ] && [ "$(n docker)" != "$(readlink /proc/1/ns/mnt)" ] && echo yes')"
check "kernel command line" apparmor=0 "$(g grep -ow apparmor=0 /proc/cmdline)"
check "kernel command line (bounce buffer)" swiotlb=2048 "$(g grep -ow swiotlb=2048 /proc/cmdline)"
check "krun-files Samba only on loopback" yes "$(g bash -c 'p=$(awk "\$1 == \"smb\" && \$2 == \"ports\" { print \$4 }" /etc/samba/smb.conf); [[ $(ss -Hltn "( sport = :$p or sport = :445 or sport = :139 )" | awk "{ print \$4 }") == "127.0.0.1:$p" ]] && echo yes')"
check "kernel command line (mount events)" yes "$(g grep -q MOUNT_RATE_LIMIT_BURST=100 /proc/cmdline && echo yes)"
check "docker without userland proxy" yes "$(g grep -q '"userland-proxy": *false' /etc/docker/daemon.json && echo yes)"
[[ -n $(g cat /sys/module/virtiofs/parameters/fast) ]] && echo "ok    krunfs" ||
  echo "note  krunfs does not fit kernel $kernel; file access works, but slower"
check "memory trim timer" active "$(g systemctl is-active krun-mem-trim.timer)"
check "free page reporting in 16 KiB pieces (order)" 2 "$(g cat /sys/module/page_reporting/parameters/page_reporting_order)"
pid=$(pgrep -f "$prefix/home/_lima/colima-$profile/krunkit-restful.sock" | head -1 || true)
loaded=$([[ -n $pid ]] && lsof -p "$pid" -Fn | sed -n 's/^n\(.*libkrun.*\)/\1/p' | head -1 || true)
check "krunkit loads the lab libkrun" "$prefix/lib/libkrun.1.dylib" "$loaded"
engine=$(docker --context "$ctx" version -f '{{.Server.Version}}' 2>/dev/null || true)
pinned=$(sed -nE 's/^docker-ce=[0-9]+:([0-9.]+)-.*/\1/p' "$prefix/guest/docker-packages")
if [[ $(printf '%s\n' "$pinned" "$engine" | sort -V | tail -1) == "$engine" ]]; then echo "ok    Docker Engine $engine"; else
  echo "note  Docker Engine $engine is older than $pinned, which could not be downloaded; run install.sh again later"; fi
check "docker run on $ctx" ok "$(docker --context "$ctx" run --rm alpine:3 echo ok 2>&1 | tail -1)"

# A container caches a file and the host rewrites it in place: with notifications the container sees the change
# within milliseconds, without them after up to 1 s (libkrun caps the cache timeouts until the agent connects).
dir=$(mktemp -d "$prefix/check.XXXXXX")
echo old >"$dir/f"
docker --context "$ctx" run --rm -v "$dir:/w" alpine:3 sh -c \
  'cat /w/f >/dev/null; touch /w/ready; i=0; while [ "$(cat /w/f)" != new ]; do i=$((i+1)); [ $i -gt 600 ] && exit 1; sleep 0.05; done' &
cpid=$!
for _ in $(seq 100); do [[ -e $dir/ready ]] && break; sleep 0.1; done
t0=$(perl -MTime::HiRes=time -e 'print time')
echo new >"$dir/f"
if wait "$cpid"; then
  seen=$(perl -MTime::HiRes=time -e "printf '%.2f', time - $t0")
  if awk "BEGIN { exit !($seen < 0.5) }"; then
    echo "ok    host edit visible in a container after $seen s"
  else
    echo "FAIL  host edit visible in a container only after $seen s"; fail=1
  fi
else
  echo "FAIL  host edit not visible in a container within 30 s"; fail=1
fi
rm -rf "$dir"

if [[ $(g sh -c 'test -L /run/host-services/ssh-auth.sock && echo yes') == yes ]]; then
  check "SSH agent in a container" ok "$(docker --context "$ctx" run --rm -v /run/host-services/ssh-auth.sock:/s --user 65534 alpine:3 sh -c 'test -S /s && test -w /s && echo ok' 2>&1 | tail -1)"
fi
agent=$("$prefix/bin/krun-ssh-agent" status -p "$profile")
if [[ $agent != off ]]; then
  if [[ $agent == mac-hosts ]]; then agent=--mac-hosts; else agent=; fi
  "$prefix/bin/krun-ssh-agent" on $agent -p "$profile"
  check "SSH agent in every container" /run/host-services/ssh-auth.sock "$(docker --context "$ctx" run --rm alpine:3 sh -c 'echo "$SSH_AUTH_SOCK"' 2>&1 | tail -1)"
fi
for v in ${volumes[@]+"${volumes[@]}"}; do
  # Without the share Docker would show an empty directory of the VM. Comparing listings writes nothing to the volume.
  if [[ $(docker --context "$ctx" run --rm -v "$v:/w:ro" alpine:3 ls -A /w 2>&1 | LC_ALL=C sort) == "$(ls -A "$v" | LC_ALL=C sort)" ]]; then
    echo "ok    bind mount from $v"
  else
    echo "note  $v is not shared with the VM (see \"mounts\" in $yaml)"
  fi
done
for d in /tmp /private/tmp "${TMPDIR:-/tmp}"; do
  f=$(mktemp -d "${d%/}/krun-check.XXXXXX") want=$RANDOM
  echo "$want" >"$f/f"
  got=$(docker --context "$ctx" run --rm -v "$f:/w" alpine:3 cat /w/f 2>&1 | tail -1)
  rm -rf "$f"
  if [[ $got == "$want" ]]; then echo "ok    bind mount from ${d%/}"
  else echo "note  ${d%/} is not shared with the VM (see \"mounts\" in $yaml)"; fi
done

((fail)) && die "verification failed; see Troubleshooting in $prefix/README.md"
# A Mac that loses power soon after an update would leave half-written files in the guest.
"$kc" ssh -p "$profile" -- sudo sync
sync

if ! $autostart; then
  "$prefix/bin/krun-autostart" off -p "$profile"
elif [[ ! -e $prefix/home/$profile/autostart-off ]]; then
  "$prefix/bin/krun-autostart" on -p "$profile"
fi
# Last: it tells which bundle is installed completely.
put "$bundle/MANIFEST" "$prefix/MANIFEST"
rm -f "$unfinished"

cat <<EOF

Done in $SECONDS s. The Colima profile $profile runs on the patched krun stack.

  docker context      $ctx   (docker --context $ctx ..., or: docker context use $ctx)
  going back          $prefix/bin/krun-unconfigure -p $profile   (and again: $prefix/bin/krun-configure -p $profile)
  start / stop        $kc start|stop -p $profile   (starts at login; off: $prefix/bin/krun-autostart off -p $profile)
  uninstall           $prefix/uninstall.sh --profile $profile

Details and known limits: $prefix/README.md
EOF
