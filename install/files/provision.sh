#!/bin/bash
# Usage: sudo provision.sh <kernel release>, run inside the Colima guest by install.sh. Idempotent.
# Ends with "result kernel=<release> reboot=<0|1>".
set -euo pipefail
src=$(cd "$(dirname "$0")" && pwd)
kernel=$1
export DEBIAN_FRONTEND=noninteractive

installed() { [[ $(dpkg-query -W -f '${Status}' "$1" 2>/dev/null) == *' ok installed' ]]; }

prebuilt=$src/modules/$kernel
idle_conf=/etc/modules-load.d/krun-idle.conf
installed "linux-image-$kernel" || apt-get update -q
if installed "linux-image-$kernel" || apt-cache show "linux-image-$kernel" >/dev/null 2>&1; then
  if [[ -d /usr/src/virtiofs-poll-1 ]]; then # bundles up to 1.1.2 built the module here
    dkms remove virtiofs-poll/1 --all >/dev/null 2>&1 || true
    rm -rf /usr/src/virtiofs-poll-1
  fi
  installed "linux-image-$kernel" && installed "linux-modules-$kernel" ||
    apt-get install -y -q "linux-image-$kernel" "linux-modules-$kernel"
  updates=/lib/modules/$kernel/updates
  if ! diff -rq "$prebuilt" "$updates" >/dev/null 2>&1; then
    install -D -m 0644 -t "$updates" "$prebuilt"/*.ko.zst
    depmod "$kernel"
  fi
  echo krun_idle >$idle_conf
else
  # shortcut: assumes noble's HWE meta still points to a 7.0 kernel; prepare-source.sh fails on anything else.
  echo "linux-image-$kernel is not in the archive any more, building the module for the current HWE kernel" >&2
  prebuilt=
  rm -f $idle_conf
  # Before the kernel, because its package builds every module DKMS knows.
  dst=/usr/src/virtiofs-poll-1
  if ! diff -rq "$src/virtiofs-poll" "$dst" >/dev/null 2>&1; then
    dkms remove virtiofs-poll/1 --all >/dev/null 2>&1 || true
    rm -rf "$dst"
    cp -r "$src/virtiofs-poll" "$dst"
  fi
  apt-get install -y -q dkms linux-generic-hwe-24.04
  kernel=$(find /boot -name 'vmlinuz-7.0.*-generic' | sed 's|.*/vmlinuz-||' | sort -V | tail -1)
  if [[ $(dkms status -m virtiofs-poll -v 1 -k "$kernel") != *installed* ]]; then
    dkms install virtiofs-poll/1 -k "$kernel"
  fi
fi
test -e "/boot/vmlinuz-$kernel"

# Docker comes with the VM image, in the version of the day that image was built. A newer one than ours stays.
docker=() docker_updated=0
while IFS='=' read -r name version; do
  if dpkg --compare-versions "$(dpkg-query -W -f '${Version}' "$name" 2>/dev/null)" lt "$version"; then docker+=("$name=$version"); fi
done <"$src/docker-packages"
if ((${#docker[@]})); then
  apt_docker() { apt-get -q -y --allow-change-held-packages -o Dpkg::Options::=--force-confold "$@"; }
  if apt-get update -q -o Dir::Etc::sourcelist=sources.list.d/docker.list -o Dir::Etc::sourceparts=- -o APT::Get::List-Cleanup=0 &&
    apt_docker --download-only install "${docker[@]}"; then
    apt_docker install "${docker[@]}"
    apt-mark hold containerd.io docker-ce docker-ce-cli >/dev/null
    docker_updated=1
  else
    echo "Docker could not be downloaded, the VM keeps the version it has" >&2
  fi
fi

echo 'options virtiofs poll_us=50' >/etc/modprobe.d/virtiofs-poll.conf

if ! cmp -s "$src/notify-agent/krun-notify-agent" /usr/local/bin/krun-notify-agent ||
   ! cmp -s "$src/notify-agent/krun-notify-agent.service" /etc/systemd/system/krun-notify-agent.service; then
  install -m 0755 "$src/notify-agent/krun-notify-agent" /usr/local/bin/krun-notify-agent
  install -m 0644 "$src/notify-agent/krun-notify-agent.service" /etc/systemd/system/krun-notify-agent.service
  systemctl daemon-reload
  systemctl enable krun-notify-agent
  systemctl restart krun-notify-agent
fi

# krun-files (Mac side): Samba shares Docker volumes and container files on the VM's loopback only; Lima forwards
# the port to 127.0.0.1 on the Mac. The krunfiles user gets its password from krun-files mount.
put() { # <mode> <dst>, content on stdin; returns 0 if the file changed
  local tmp
  tmp=$(mktemp)
  cat >"$tmp"
  if cmp -s "$tmp" "$2"; then rm -f "$tmp"; return 1; fi
  install -m "$1" "$tmp" "$2" && rm -f "$tmp"
}
# krun-ssh-agent (Mac side) links krun-runc before Docker's runc.
mkdir -p /usr/local/lib/krun-lab
put 0755 /usr/local/lib/krun-lab/krun-runc <"$src/krun-runc" || true
put 0644 /usr/local/lib/krun-lab/ssh_known_hosts <"$src/ssh_known_hosts" || true
if ! installed samba; then
  apt-get update -q
  # policy-rc.d keeps the package's smbd (all interfaces, port 445) from starting before our smb.conf is in place.
  printf '#!/bin/sh\nexit 101\n' >/usr/sbin/policy-rc.d && chmod 0755 /usr/sbin/policy-rc.d
  apt-get install -y -q --no-install-recommends samba samba-vfs-modules || { rm -f /usr/sbin/policy-rc.d; exit 1; }
  rm -f /usr/sbin/policy-rc.d
fi
id krunfiles >/dev/null 2>&1 || useradd --system --no-create-home --shell /usr/sbin/nologin krunfiles
port=$((44500 + $(hostname | cksum | cut -d' ' -f1) % 500))
smb=0
put 0644 /etc/samba/smb.conf <<EOF && smb=1
# Written by krun-lab provision.sh
[global]
  server role = standalone server
  interfaces = 127.0.0.1
  bind interfaces only = yes
  smb ports = $port
  disable netbios = yes
  server min protocol = SMB3
  map to guest = never
  passdb backend = tdbsam
  load printers = no
  printing = bsd
  printcap name = /dev/null
  disable spoolss = yes
  logging = systemd
  log level = 1
  unix extensions = no
  valid users = krunfiles
  force user = root
  vfs objects = catia fruit streams_xattr
  fruit:metadata = stream
  fruit:nfs_aces = no
  fruit:posix_rename = yes
  fruit:wipe_intentionally_left_blank_rfork = yes
  fruit:delete_empty_adfiles = yes
  veto files = /.DS_Store/
  delete veto files = yes

[volumes]
  path = /run/krun-files/volumes
  read only = no
  inherit owner = unix only
  inherit permissions = yes
  map archive = no

[containers]
  path = /run/krun-files/containers
  read only = yes
  wide links = yes
  # Endless files (/dev/zero, /proc/kcore) and loops (/proc/self) would hang Finder previews and IDE indexers.
  veto files = /.DS_Store/proc/sys/dev/
EOF
put 0755 /usr/local/sbin/krun-files-refresh <<'EOF' && smb=1
#!/bin/bash
# Usage: krun-files-refresh [--watch]
# Lays out what Samba shares for krun-files on the Mac: /run/krun-files/volumes/<name> bind mounts of Docker volume
# data, /run/krun-files/containers/<name> symlinks to /proc/<pid>/root of running containers. --watch: again on
# every Docker container or volume event.
set -uo pipefail
root=/run/krun-files
if ! mountpoint -q "$root"; then
  mkdir -p "$root"
  mount -t tmpfs -o mode=0755,size=4m krun-files "$root"
  mount --make-private "$root"
fi
mkdir -p "$root/volumes" "$root/containers"

refresh() {
  local d name pid
  declare -A vol=() ctr=()
  for d in /var/lib/docker/volumes/*/_data; do
    [[ -d $d ]] || continue
    name=${d%/_data}
    vol[${name##*/}]=$d
  done
  # Bind mounts, so that Samba can share volumes without following symlinks out of the share.
  for d in "$root"/volumes/*; do
    [[ -e $d || -L $d ]] || continue
    name=${d##*/}
    if [[ ${vol[$name]:-} ]] && mountpoint -q "$d"; then
      unset "vol[$name]"
      continue
    fi
    umount -l "$d" 2>/dev/null
    rmdir "$d" 2>/dev/null
  done
  for name in "${!vol[@]}"; do
    mkdir -p "$root/volumes/$name" && mount --bind "${vol[$name]}" "$root/volumes/$name"
  done

  # The containerd image store mounts a container's root file system only in the container's mount namespace.
  while read -r name pid; do
    [[ $name && $pid != 0 ]] && ctr[${name#/}]=/proc/$pid/root
  done < <(docker ps -q | xargs -r docker inspect -f '{{.Name}} {{.State.Pid}}' 2>/dev/null)
  for d in "$root"/containers/*; do
    [[ -L $d ]] || continue
    name=${d##*/}
    [[ $(readlink "$d") == "${ctr[$name]:-}" ]] && { unset "ctr[$name]"; continue; }
    rm -f "$d"
  done
  for name in "${!ctr[@]}"; do
    ln -sfn "${ctr[$name]}" "$root/containers/$name"
  done
}

refresh
[[ ${1:-} == --watch ]] || exit 0
docker events --format '{{.Type}}' --filter type=container --filter type=volume \
  --filter event=start --filter event=die --filter event=rename --filter event=create --filter event=destroy |
  while read -r _; do refresh; done
EOF
put 0644 /etc/systemd/system/krun-files.service <<'EOF' && smb=1
[Unit]
Description=krun-files: Docker volumes and container files for Samba
After=docker.service

[Service]
ExecStart=/usr/local/sbin/krun-files-refresh --watch
Restart=always
RestartSec=5

[Install]
WantedBy=docker.service
EOF
if ((smb)); then
  systemctl daemon-reload
  systemctl disable --now nmbd samba-ad-dc >/dev/null 2>&1 || true
  systemctl disable krun-files >/dev/null 2>&1 # drops the old multi-user.target link
  systemctl enable krun-files smbd >/dev/null 2>&1
  systemctl restart krun-files smbd
fi

# systemd ignores mount events for a second after 5 of them; at boot that blocks everything behind an automount.
mount_limit=SYSTEMD_DEFAULT_MOUNT_RATE_LIMIT_BURST=100
# The last two save idle wakeups: no memory accounting for kernel objects and sockets, RCU callbacks off the vCPUs' timers.
kernel_args="apparmor=0 swiotlb=2048 $mount_limit cgroup.memory=nokmem,nosocket rcu_nocbs=all"
grub=0
for arg in $kernel_args; do
  grep -q "^GRUB_CMDLINE_LINUX=\".*$arg" /etc/default/grub && continue
  sed -i -E "s/^GRUB_CMDLINE_LINUX=\"(.*)\"\$/GRUB_CMDLINE_LINUX=\"\1 $arg\"/" /etc/default/grub
  grub=1
done
default="GRUB_DEFAULT=\"Advanced options for Ubuntu>Ubuntu, with Linux $kernel\""
if [[ $(cat /etc/default/grub.d/99-krun-lab-kernel.cfg 2>/dev/null) != "$default" ]]; then
  echo "$default" >/etc/default/grub.d/99-krun-lab-kernel.cfg
  grub=1
fi
((grub)) && update-grub 2>&1 | tail -1

# The default here is 8 MiB, which fills the page cache (memory of the Mac) with file parts nobody reads.
if put 0644 /etc/udev/rules.d/60-krun-readahead.rules <<'EOF'; then
ACTION=="add|change", SUBSYSTEM=="block", KERNEL=="vd[a-z]", ATTR{queue/read_ahead_kb}="128"
EOF
  udevadm control --reload && udevadm trigger --subsystem-match=block
fi

# Periodic kernel work that wakes an idle VM.
if printf 'vm.stat_interval = 30\nvm.compaction_proactiveness = 0\nkernel.watchdog = 0\n' | put 0644 /etc/sysctl.d/60-krun-idle.conf; then
  sysctl -q -p /etc/sysctl.d/60-krun-idle.conf
fi

reboot=$docker_updated
[[ $(uname -r) == "$kernel" ]] || reboot=1
for arg in $kernel_args; do grep -qw "$arg" /proc/cmdline || reboot=1; done
[[ $(cat /sys/module/virtiofs/parameters/poll_us 2>/dev/null) == 50 ]] || reboot=1
# A rebuilt module (new bundle) is only loaded at the next boot.
[[ $(modinfo -k "$kernel" -F srcversion virtiofs 2>/dev/null) == "$(cat /sys/module/virtiofs/srcversion 2>/dev/null)" ]] || reboot=1
if [[ -e $idle_conf && $(modinfo -k "$kernel" -F srcversion krun_idle 2>/dev/null) != "$(cat /sys/module/krun_idle/srcversion 2>/dev/null)" ]]; then reboot=1; fi

# Disk space: older kernels go once the tested kernel runs, the journal is capped, the data disk
# (which Lima mounts without discard) is trimmed daily instead of weekly, apt's package cache is dropped.
if [[ $(uname -r) == "$kernel" ]]; then
  old=$(dpkg-query -W -f '${Package} ${Status}\n' linux-image-virtual linux-headers-virtual 'linux-image-[67].*' \
    'linux-modules-[67].*' 'linux-modules-extra-[67].*' 'linux-headers-[67].*' 'linux-hwe-*-headers-*' 2>/dev/null |
    awk -v keep="${kernel%-generic}" '/ installed$/ && $1 !~ keep"(-|$)" { print $1 }' || true)
  if [[ -n $old ]]; then apt-get purge -y -q $old >/dev/null; fi
  # Compiler and headers of the bundles that built the module here.
  if [[ -n $prebuilt ]] && installed dkms; then
    apt-get purge -y -q --auto-remove dkms "linux-headers-$kernel" >/dev/null
  fi
fi
mkdir -p /etc/systemd/journald.conf.d /etc/systemd/system/fstrim.timer.d \
  /etc/systemd/system/fstrim.service.d
if printf '[Journal]\nSystemMaxUse=200M\n' | put 0644 /etc/systemd/journald.conf.d/krun-lab.conf; then
  systemctl restart systemd-journald
  journalctl --vacuum-size=200M >/dev/null 2>&1
fi
if printf '[Timer]\nOnCalendar=\nOnCalendar=daily\n' | put 0644 /etc/systemd/system/fstrim.timer.d/krun-lab.conf; then
  systemctl daemon-reload
fi
# Ubuntu's service trims only what /etc/fstab lists, and the data disk is not in there.
if printf '[Service]\nExecStart=\nExecStart=/sbin/fstrim --all --verbose --quiet-unsupported\n' |
  put 0644 /etc/systemd/system/fstrim.service.d/krun-lab.conf; then
  systemctl daemon-reload
fi
apt-get clean

# Boot time: Colima starts containerd and docker itself once the data disk is mounted; started at boot they only
# compete with it (and could write to the root disk's /var/lib/docker). gvproxy has no IPv6, so networkd's wait
# for an IPv6 link-local address only delays network-online.target (and sshd) by ~1.6 s.
systemctl disable docker.service docker.socket containerd.service >/dev/null 2>&1
mkdir -p /etc/systemd/network/10-netplan-eth0.network.d
printf '[Network]\nLinkLocalAddressing=no\nIPv6AcceptRA=no\n' | put 0644 /etc/systemd/network/10-netplan-eth0.network.d/krun-lab.conf || true

# Memory back to the Mac: the krunkit wrapper turns on libkrun's replace mode for free page reports. The guest
# reports free 16 KiB pieces (one Mac page, as Docker VMM does) instead of 2 MiB blocks, so freed memory goes back
# without compaction. This timer frees page cache that nobody has used for a few minutes.
printf 'w- /sys/module/page_reporting/parameters/page_reporting_order - - - - 2\n' |
  put 0644 /etc/tmpfiles.d/krun-lab-page-reporting.conf || true
echo 2 >/sys/module/page_reporting/parameters/page_reporting_order 2>/dev/null || true
put 0755 /usr/local/sbin/krun-mem-trim <<'EOF' || true
#!/bin/bash
# Usage: krun-mem-trim [seconds]. The kernel parks freed pages in per-CPU lists, over 1 GiB of them after a few
# containers, and does not report those to the Mac. A low limit all the time makes page faults 10 to 20 % slower, so it
# only applies for a moment, which empties the lists.
if awk '/^ +count:/ { n += $2 } END { exit n < 65536 }' /proc/zoneinfo; then
  sysctl -q -w vm.percpu_pagelist_high_fraction=500
  sysctl -q -w vm.percpu_pagelist_high_fraction=0
fi
# Every two minutes: drop page cache that nobody has used for that many seconds, about 4 to 6 minutes in practice. This
# starts a new MGLRU generation in each memory cgroup; the kernel keeps at most four, so more frequent runs would never
# see old pages.
stamp=/run/krun-mem-trim.aged
[[ -n ${1:-} || ! -e $stamp || -n $(find "$stamp" -mmin +1.9) ]] || exit 0
touch "$stamp"
lru=/sys/kernel/debug/lru_gen max=$((${1:-200} * 1000)) dead=0
while read -r op id node gen rest; do
  # Most cache is left behind by removed containers. Their cgroups cannot be addressed any more, but a reclaim from the
  # root takes them first.
  if [[ $op == dead ]]; then dead=$id; else echo "$op $id $node $gen 0" >$lru; fi
done 2>/dev/null < <(awk -v max=$max '
  function flush(i, old) {
    if (!n) return
    if (path != "/" && system("test -d \"/sys/fs/cgroup" path "\"")) { if (age[n-1] > max) dead += pages }
    else {
      old = -1
      for (i = 0; i < n - 2; i++) if (age[i] > max) old = gen[i]
      if (old >= 0) print "-", id, node, old
      print "+", id, node, gen[n-1]
    }
    n = pages = 0
  }
  $1 == "memcg" { flush(); id = $2; path = $3; next }
  $1 == "node" { flush(); node = $2; next }
  { gen[n] = $1; age[n++] = $2; pages += $4 }
  END { flush(); print "dead", int(dead) }' $lru)
page=$(getconf PAGESIZE)
((dead == 0)) || echo "$((dead * page)) swappiness=0" >/sys/fs/cgroup/memory.reclaim 2>/dev/null || true
echo 1 >/proc/sys/vm/compact_memory 2>/dev/null || true
EOF
put 0644 /etc/systemd/system/krun-mem-trim.service <<'EOF' || true
[Unit]
Description=krun-lab: give idle page cache back to the Mac
[Service]
Type=oneshot
ExecStart=/usr/local/sbin/krun-mem-trim
EOF
if put 0644 /etc/systemd/system/krun-mem-trim.timer <<'EOF'; then
[Unit]
Description=krun-lab: give idle page cache back to the Mac
[Timer]
OnBootSec=2min
OnUnitActiveSec=30s
AccuracySec=5s
[Install]
WantedBy=timers.target
EOF
  systemctl daemon-reload
fi
systemctl enable --now krun-mem-trim.timer >/dev/null 2>&1

# Bind mounts of the Mac's /tmp. Only Docker and containerd see it as /tmp: on the guest's own /tmp, systemd-tmpfiles
# would delete the Mac's files. The two must share one mount namespace, as each uses mounts the other makes.
mkdir -p /etc/systemd/system/docker.service.d /etc/systemd/system/containerd.service.d
[[ -e /var/folders ]] || ln -s /private/var/folders /var/folders
units=0
put 0755 /usr/local/sbin/krun-docker-ns <<'EOF' && units=1
#!/bin/bash
# Usage: krun-docker-ns create | run <service>
set -euo pipefail
dir=/run/krun-docker-ns
case $1 in
create)
  mkdir -p "$dir"
  mountpoint -q "$dir" || mount --bind "$dir" "$dir"
  # A namespace file can only be pinned on a private mount.
  mount --make-private "$dir"
  # The socket of the forwarded SSH agent lies in the guest's /tmp, which Docker would no longer see.
  mkdir -p "$dir/guest/tmp"
  mountpoint -q "$dir/guest/tmp" || mount --bind /tmp "$dir/guest/tmp"
  touch "$dir/mnt"
  # rslave: later guest mounts (the data disk) arrive, Docker's do not leave. rshared: containers may ask for it.
  unshare --mount="$dir/mnt" --propagation slave sh -ec '
    mount --make-rshared /
    if mountpoint -q /private/tmp; then mount --bind /private/tmp /tmp; fi'
  ;;
run)
  # Colima writes docker.service.d/docker.conf at every start, so its command line is read, not copied.
  cmd=$({ cat "/usr/lib/systemd/system/$2.service" "/etc/systemd/system/$2.service.d/docker.conf" 2>/dev/null || true; } |
    sed -n 's/^ExecStart=\(..*\)/\1/p' | tail -1)
  export TMPDIR=/var/tmp
  # shellcheck disable=SC2086
  exec nsenter --mount="$dir/mnt" $cmd
  ;;
esac
EOF
put 0644 /etc/systemd/system/krun-docker-ns.service <<'EOF' && units=1
[Unit]
Description=krun-lab: mount namespace of Docker and containerd, with the Mac's /tmp
Before=containerd.service docker.service
[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/sbin/krun-docker-ns create
ExecStop=/bin/umount /run/krun-docker-ns/mnt /run/krun-docker-ns/guest/tmp
EOF
for s in docker containerd; do
  put 0644 "/etc/systemd/system/$s.service.d/zz-krun-lab-ns.conf" <<EOF && units=1
[Unit]
Requires=krun-docker-ns.service
After=krun-docker-ns.service
[Service]
ExecStart=
ExecStart=/usr/local/sbin/krun-docker-ns run $s
EOF
done
if ((units)); then systemctl daemon-reload; reboot=1; fi
echo "result kernel=$kernel reboot=$reboot"
