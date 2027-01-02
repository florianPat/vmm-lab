#!/bin/bash
# Usage: packlama-update.sh check
#        packlama-update.sh test <new bundle> [old bundle]
# check  prints what is new upstream and whether our patches still apply. Works in temporary clones only.
# test   installs the old bundle in a home directory of its own, updates it to the new one, puts the newest Docker,
#        Compose and Buildx in and runs the checks. Bundles are directories in install/dist. Takes about 6 minutes.
# Neither pushes, releases or touches the daily VM. Exit code 1: something needs a look.
set -uo pipefail
lab=$(cd "$(dirname "$0")/.." && pwd)
failed=0
title() { printf '\n## %s\n' "$*"; }
ok() { echo "ok    $*"; }
bad() { echo "FAIL  $*"; failed=1; }
same() { if [[ $2 == "$3" ]]; then ok "$1: $2"; else bad "$1: '$2', expected '$3'"; fi; }
pin() { sed -nE "s/.*(^| )$1=([^ ]+).*/\2/p" "$lab/install/build-bundle.sh" | head -1; }
latest() { gh api "repos/$1/releases/latest" -q .tag_name; }

# Rebases or merges our commits in a clone that borrows the objects of the working copy.
try_upstream() { # <repo> <our commit> <upstream url> <upstream branch> rebase|merge
  local dir=$tmp/$1 behind
  if ! git clone -q --shared --no-checkout "$lab/$1" "$dir" || ! git -C "$dir" fetch -q "$3" "$4"; then
    bad "$1: upstream not reachable"
    return
  fi
  git -C "$dir" checkout -q --detach "$2"
  behind=$(git -C "$dir" rev-list --count "HEAD..FETCH_HEAD")
  if ((behind == 0)); then ok "$1: nothing new on $4"; return; fi
  echo "new   $1: $behind commits on $4, $(git -C "$dir" rev-list --count --no-merges FETCH_HEAD..HEAD) of ours"
  git -C "$dir" log --no-merges --format='        %h %s' HEAD..FETCH_HEAD | grep -v 'build(deps)' | head -40
  if [[ $5 == rebase ]]; then
    git -C "$dir" rebase FETCH_HEAD >/dev/null 2>&1
  else
    git -C "$dir" -c user.name=check -c user.email=check@localhost merge --no-edit FETCH_HEAD >/dev/null 2>&1
  fi && ok "$1: $5 without conflicts" ||
    bad "$1: $5 has conflicts in $(git -C "$dir" diff --name-only --diff-filter=U | tr '\n' ' ')"
}

check() {
  tmp=$(mktemp -d) && trap 'rm -rf "$tmp"' EXIT
  title "Upstream"
  try_upstream lima "$(pin LIMA)" https://github.com/lima-vm/lima.git master rebase
  try_upstream colima "$(pin COLIMA)" https://github.com/abiosoft/colima.git main rebase
  try_upstream libkrun "$(pin LIBKRUN)" https://github.com/libkrun/libkrun.git stable-1.19.x rebase
  try_upstream colima-ui HEAD https://github.com/vnknowledge2014/colima-ui.git main merge
  echo "info  krunkit: $(latest libkrun/krunkit) is the newest release, we ship $(sed -nE 's/.*"krunkit ([^ ]+) .*/\1/p' "$lab/install/build-bundle.sh")"
  echo "info  libkrun: $(latest libkrun/libkrun) is the newest release"

  title "Guest kernel"
  local have=$(pin KERNEL) new version f missing=0 mod=$lab/guest/virtiofs-poll
  read -r new version < <(curl -fsS http://ports.ubuntu.com/ubuntu-ports/dists/noble-updates/main/binary-arm64/Packages.gz | gunzip |
    awk '/^Package: linux-image-7\.0\.0-[0-9]+-generic$/ { p = $2 } /^Version:/ { if (p) print substr(p, 13), $2; p = "" }' | sort -V | tail -1)
  if [[ -z ${new:-} ]]; then
    bad "kernel list of Ubuntu not readable"
  elif [[ $new == "$have" ]]; then
    ok "kernel: $have is the newest"
  else
    version=${version%%~*}
    echo "new   kernel: $new, we ship $have"
    mkdir -p "$tmp/kernel/krunfs"
    for f in $(cd "$mod" && git ls-files krunfs | grep '\.[ch]$' | sed 's|krunfs/||'); do
      # Launchpad often answers with an error 500.
      curl -fsS --retry 8 --retry-all-errors --retry-delay 2 -o "$tmp/kernel/krunfs/$f" \
        "https://git.launchpad.net/~ubuntu-kernel/ubuntu/+source/linux/+git/resolute/plain/fs/fuse/$f?h=Ubuntu-$version" 2>/dev/null || missing=1
    done
    if ((missing)); then
      bad "kernel: sources of $version not completely readable from Launchpad"
    elif patch -s -d "$tmp/kernel/krunfs" -p1 --forward <"$mod/patches/virtiofs-poll.patch" >/dev/null &&
      patch -s -d "$tmp/kernel/krunfs" -p1 --forward <"$mod/patches/krunfs.patch" >/dev/null; then
      ok "kernel: both patches of the module apply to $version"
    else
      bad "kernel: the patches of the module do not apply to $version"
    fi
  fi

  title "Docker"
  local packages name newest
  packages=$(curl -fsS https://download.docker.com/linux/ubuntu/dists/noble/stable/binary-arm64/Packages | awk '/^Package:/ { p = $2 } /^Version:/ { print p, $2 }')
  while IFS='=' read -r name version; do
    newest=$(awk -v p="$name" '$1 == p { print $2 }' <<<"$packages" | sort -V | tail -1)
    if [[ -z $newest ]]; then bad "$name: package list of Docker not readable"
    elif [[ $newest == "$version" ]]; then ok "$name: $version is the newest"
    else echo "new   $name: $newest, we ship $version"; fi
  done <"$lab/install/files/docker-packages"
  echo "info  newest: Engine $(latest moby/moby), Compose $(latest docker/compose), Buildx $(latest docker/buildx)"

  title "Host keys"
  local hosts=$lab/install/files/krun-runc/ssh_known_hosts host name port keys key
  for host in $(cut -d' ' -f1 "$hosts" | sort -u); do
    name=${host#[} port=22
    [[ $name != *]:* ]] || { port=${name#*]:}; name=${name%%]*}; }
    keys=$(ssh-keyscan -T 8 -p "$port" "$name" 2>/dev/null | grep -v '^#' | cut -d' ' -f2-)
    if [[ -z $keys ]]; then echo "note  $host does not answer"; continue; fi
    while read -r key; do
      grep -qxF "$key" <<<"$keys" || bad "$host no longer has the key ${key%% *}; compare with the keys it publishes"
    done < <(awk -v h="$host" '$1 == h { print $2, $3 }' "$hosts")
  done
  ((failed)) || ok "all pinned keys are still in use"
}

daily() { echo "$(docker context show) $(pgrep -f "$HOME/.krun-lab/home/_lima/colima-krun/krunkit-restful.sock" | head -1)"; }

test_bundle() {
  local new=$1 old=${2:-} profile=ktest before p url want log
  home=/Users/Shared/packlama-test
  [[ -x $new/install.sh && ( -z $old || -x $old/install.sh ) ]] || { echo "error: no such bundle" >&2; exit 2; }
  new=$(cd "$new" && pwd); [[ -z $old ]] || old=$(cd "$old" && pwd)
  [[ ! -e $home ]] || { echo "error: $home exists, from a run that was killed?" >&2; exit 2; }
  before=$(daily)
  E() { env -i HOME=$home USER="$USER" LOGNAME="$USER" TMPDIR="$TMPDIR" LANG=en_US.UTF-8 SSH_AUTH_SOCK="$home/agent.sock" \
    PATH=/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin "$@" </dev/null; }
  dk() { E docker --context colima-$profile "$@"; }
  vm() { E "$home/.krun-lab/bin/krun-colima" ssh -p $profile -- "$@"; }
  log=$lab/install/dist/update-test.log; : >"$log"
  mkdir -p "$home/Library/Caches" "$home/.docker/cli-plugins" "$home/w"
  trap cleanup EXIT
  for p in lima colima; do
    [[ ! -d $HOME/Library/Caches/$p ]] || cp -Rc "$HOME/Library/Caches/$p" "$home/Library/Caches/"
  done
  ssh-keygen -q -t ed25519 -N '' -C throw-away -f "$home/id"
  agent=$(ssh-agent -a "$home/agent.sock" | sed -n 's/^SSH_AGENT_PID=\([0-9]*\).*/\1/p')
  SSH_AUTH_SOCK=$home/agent.sock ssh-add -q "$home/id"

  setup() { # <bundle> [size options]
    local bundle=$1 rc; shift
    echo "== $(basename "$bundle")" >>"$log"
    E "$bundle/install.sh" --profile $profile "$@" --no-activate --no-autostart >>"$log" 2>&1
    rc=$?
    # ssh reads the config of the real home directory; without this the VM would get the agent named there.
    ln -sfn "$home/agent.sock" "$home/.krun-lab/home/ssh-agent.sock"
    return $rc
  }

  title "Installation"
  if ! setup "${old:-$new}" --cpus 4 --memory 4 --disk 20; then bad "$(basename "${old:-$new}") does not install, see $log"; return; fi
  ok "$(basename "${old:-$new}") installed"
  if [[ -n $old ]]; then
    dk volume create keep >/dev/null
    dk run --rm -v keep:/v alpine:3 sh -c 'seq 1 100000 >/v/a; sync' >/dev/null 2>&1
    dk run -d --name survivor --restart always alpine:3 sleep 1000000 >/dev/null
    if ! setup "$new"; then bad "update to $(basename "$new") fails, see $log"; return; fi
    ok "updated to $(basename "$new")"
    same "volume after the update" "$(dk run --rm -v keep:/v alpine:3 md5sum /v/a | cut -d' ' -f1)" "$(seq 1 100000 | md5)"
    same "container after the update" "$(dk inspect -f '{{.State.Status}}' survivor)" running
  fi
  same "kernel" "$(vm uname -r)" "$(awk '$1 == "kernel" { print $2 }' "$new/MANIFEST")"
  same "Docker packages" "$(vm dpkg-query -W -f '${Package}=${Version}\n' $(cut -d= -f1 "$new/payload/guest/docker-packages") | sort | paste -sd' ' -)" "$(sort "$new/payload/guest/docker-packages" | paste -sd' ' -)"
  same "Docker packages on hold" "$(vm apt-mark showhold | paste -sd' ' -)" "containerd.io docker-ce docker-ce-cli"
  # The installer only notes this, because files still work, just slower.
  same "module comes compiled" "$(vm sh -c 'cd /lib/modules/$(uname -r)/updates && find . -type f | sort; command -v dkms || true' | tr '\n' ' ')" "./krun_idle.ko.zst ./virtiofs.ko.zst "
  same "krun_idle is active" "$(vm cat /sys/devices/system/cpu/cpuidle/current_driver)" krun_idle
  if [[ $(vm cat /sys/module/virtiofs/parameters/fast 2>/dev/null) -gt 0 ]]; then ok "krunfs runs on this kernel"; else bad "krunfs does not fit this kernel"; fi

  title "Newest Docker"
  if E "$home/.krun-lab/bin/krun-colima" update -p $profile >>"$log" 2>&1; then
    same "Engine" "docker-v$(dk version -f '{{.Server.Version}}')" "$(latest moby/moby)"
  else
    bad "colima update fails, see $log"
  fi
  # The installer may have pointed docker to Homebrew's plugins; the downloaded ones are to be tested.
  if [[ -s $home/.docker/config.json ]]; then
    jq 'del(.cliPluginsExtraDirs)' "$home/.docker/config.json" >"$home/config" && cp "$home/config" "$home/.docker/config.json"
  fi
  for p in compose buildx; do
    want=$(latest docker/$p)
    if [[ $p == compose ]]; then url=docker-compose-darwin-aarch64; else url=buildx-$want.darwin-arm64; fi
    # Buildx leaves the macOS files out of its checksums.txt.
    if curl -fsSL --retry 3 -o "$home/$url" "https://github.com/docker/$p/releases/download/$want/$url" &&
      [[ $(gh api "repos/docker/$p/releases/tags/$want" -q ".assets[] | select(.name == \"$url\") | .digest") == "sha256:$(shasum -a 256 "$home/$url" | cut -d' ' -f1)" ]]; then
      install -m 0755 "$home/$url" "$home/.docker/cli-plugins/docker-$p"
      if [[ $(dk $p version) == *"$want"* ]]; then ok "$p $want"; else bad "$p $want does not run"; fi
    else
      bad "$p $want: download or checksum wrong"
    fi
  done
  mkdir -p "$home/w/app/src" && echo hello >"$home/w/app/src/index.html"
  cat >"$home/w/app/Dockerfile" <<'D'
FROM nginx:alpine
RUN --mount=type=cache,target=/c date >/c/d && echo built >/built
D
  cat >"$home/w/app/compose.yaml" <<'C'
services:
  web:
    build: .
    ports: ["127.0.0.1:18099:80", "18098:80"]
    volumes: ["./src:/usr/share/nginx/html:ro"]
    healthcheck: { test: ["CMD", "wget", "-qO-", "http://127.0.0.1/"], interval: 1s, retries: 20 }
  client:
    image: alpine:3
    depends_on: { web: { condition: service_healthy } }
    command: wget -qO- http://web/
C
  if E docker --context colima-$profile compose -f "$home/w/app/compose.yaml" up -d --build --wait web >>"$log" 2>&1; then
    same "Compose service from the Mac" "$(curl -s -m 5 http://127.0.0.1:18099/)" hello
    echo changed >"$home/w/app/src/index.html"; sleep 0.5
    same "edit on the Mac" "$(curl -s -m 5 http://127.0.0.1:18099/)" changed
    same "port on all addresses" "$(curl -s -m 5 "http://127.0.0.1:18098/?all")" changed
    # The way through SSH also works, only slower. It shows another client address.
    same "its client address, so not through SSH" "$(E docker --context colima-$profile compose -f "$home/w/app/compose.yaml" logs --no-log-prefix web 2>>"$log" | tee -a "$log" | awk '/GET \/\?all/ { print $1 }')" 192.168.5.2
    same "second service" "$(E docker --context colima-$profile compose -f "$home/w/app/compose.yaml" run --rm client 2>>"$log" | tail -1)" changed
    E docker --context colima-$profile compose -f "$home/w/app/compose.yaml" down >>"$log" 2>&1
  else
    bad "Compose project does not start, see $log"
  fi

  title "SSH agent"
  if [[ -x $home/.krun-lab/bin/krun-ssh-agent ]]; then
    E "$home/.krun-lab/bin/krun-ssh-agent" on -p $profile >>"$log" 2>&1
    dk run -d --name agent alpine:3 sleep 1000 >/dev/null
    same "docker run" "$(dk run --rm alpine:3 sh -c 'test -S "$SSH_AUTH_SOCK" && echo yes')" yes
    same "docker exec" "$(dk exec -u 1000 agent sh -c 'test -w "$SSH_AUTH_SOCK" && echo yes')" yes
    E "$home/.krun-lab/bin/krun-ssh-agent" off -p $profile >>"$log" 2>&1
    same "switched off" "$(dk run --rm alpine:3 sh -c 'echo "[$SSH_AUTH_SOCK]"')" "[]"
  fi

  title "Disk sync"
  waits() { ps -Eww -o command= -p "$(pgrep -f "krunkit-bin .*$home/.krun-lab/home/_lima/colima-$profile/")" | grep -q KRUN_BLK_LAZY_SYNC_MS= && echo no || echo yes; }
  same "fsync waits for the SSD" "$(waits)" no
  E "$home/.krun-lab/bin/krun-disk-sync" on -p $profile >>"$log" 2>&1
  E "$home/.krun-lab/bin/krun-colima" restart -p $profile >>"$log" 2>&1
  same "after krun-disk-sync on" "$(waits)" yes
  E "$home/.krun-lab/bin/krun-disk-sync" off -p $profile >>"$log" 2>&1

  title "Files"
  mkdir -p "$home/w/fs"
  dk pull -q python:3-alpine >/dev/null
  cp "$lab/tools/fs-semantics.py" "$home/w/"
  dk run --rm -v "$home/w/fs-semantics.py:/t.py:ro" -v "$home/w/fs:/x" python:3-alpine python3 /t.py /x >"$home/bind" 2>&1
  dk run --rm -v "$home/w/fs-semantics.py:/t.py:ro" -v reference:/x python:3-alpine python3 /t.py /x >"$home/volume" 2>/dev/null
  if [[ $(wc -l <"$home/volume") -gt 50 ]] && diff "$home/volume" "$home/bind"; then ok "bind mount behaves like ext4"; else bad "bind mount differs from ext4"; fi
  mkdir -p "$home/w/fs-owner/repo" && git -C "$home/w/fs-owner/repo" init -q
  for p in 600 644 755; do echo x >"$home/w/fs-owner/host$p"; chmod $p "$home/w/fs-owner/host$p"; done
  cp "$lab/tools/fs-owner.py" "$home/w/"
  if dk run --rm -v "$home/w:/x" python:3-alpine sh -c 'apk add -q git && python3 /x/fs-owner.py /x' >"$home/owner" 2>&1; then
    ok "every user owns the files of a bind mount"
  else
    bad "owner or mode on a bind mount"; grep FAIL "$home/owner" | head -5
  fi
  E python3 "$lab/bench/round37-listing-race.py" 20 3000 >"$home/race" 2>&1; tail -1 "$home/race"
  grep -q 'stale sizes 0 ghosts 0 ' "$home/race" || bad "changes during a listing"
  E python3 "$lab/bench/round37-lost-events.py" 6 2015 >"$home/lost" 2>&1; tail -1 "$home/lost"
  grep -q ': OK$' "$home/lost" || { bad "files after lost events"; tail -5 "$home/lost"; }

  title "Afterwards"
  p=$(vm sh -c 'sudo dmesg | grep -E "virtio-fs: |BUG|WARNING:|Oops|hung task|Call trace" || true' 2>/dev/null)
  if [[ -z $p ]]; then ok "nothing suspicious in the kernel log"; else bad "kernel log:"; echo "$p" | head -20; fi
  same "daily VM and docker context" "$(daily)" "$before"
}

cleanup() {
  local p
  E "$home/.krun-lab/uninstall.sh" --profile ktest --yes >/dev/null 2>&1
  [[ -z ${agent:-} ]] || kill "$agent" 2>/dev/null
  p=$(pgrep -f "$home/" || true)
  if [[ -n $p ]]; then echo "note  still running from $home, not deleted: $p"; else rm -rf "$home"; fi
}

case ${1:-} in
  check) check ;;
  test) (($# >= 2)) || { sed -n '2,8s/^# \{0,1\}//p' "$0"; exit 2; }; test_bundle "$2" "${3:-}" ;;
  *) sed -n '2,8s/^# \{0,1\}//p' "$0"; exit 2 ;;
esac
echo
if ((failed)); then echo "Something needs a look."; else echo "All good."; fi
exit "$failed"
