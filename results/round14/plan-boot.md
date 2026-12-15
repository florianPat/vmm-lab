# Round 14: where the krun start time goes, and what to cut

Question: `colima start` until `docker info` answers takes 9.1-9.5 s with krunkit (warm, AC; `start.csv`:
9.06, 9.13, 9.20, 9.28, 9.31, 9.46, 9.91; round14b 8.6-10.0) against 2.75-4.95 s for Docker VMM (warm 2.75).
This file is read-only analysis of logs and source on disk (no VM was touched). Everything marked *inferred* must
be confirmed with the measurement plan at the end.

## 1. Timeline of one warm start (03:42:47 run, `bench/round14-start.sh` window)

Sources: `results/last-start.log` (colima, 1 s resolution), the instance's `ha.stdout.log` (hostagent events,
µs), `ha.stderr.log`, `driver.stderr.log` (1 s), `krunkit.log` (UTC, µs), guest dmesg of a comparable boot
(`results/round14b/raw/dax-dmesg-never.txt`, same image, kernel and config).

| # | Phase | Host time | Duration | Evidence |
|---|---|---|---|---|
| 0 | Harness inside the timed window: `restart-krun.sh` runs `colima stop` (no-op) and `colima status`, then `colima start` (version check `limactl info`, `limactl list`, YAML write) | ...→47.x | ~0.4-0.8 s *inferred* | `krun_up` takes `s=$(mono)` before `restart-krun.sh`, which stops/checks again; first colima line 03:42:47 |
| 1 | `limactl start`: hostagent, cidata.iso rebuilt (guest agent decompressed, 21 MB ISO), usernet (gvproxy) started, external driver process started, krunkit exec | 47.x→48.705 | ≤1.0 s | ha.stderr 03:42:48 "Decompressing", "Creating iso"; krunkit.log `02:42:48.705 guest RAM: mapped` |
| 2 | Guest: EFI + GRUB + kernel + systemd + cloud-init (local, network) + DHCP from gvproxy until sshd answers through gvproxy | 48.705→~51.78 | ~3.05 s | krunkit.log `02:42:51.778`/`51.818` = vsock SSH probe right after `WaitOpeningSSHPort` returned; driver log 03:42:51 "SSH server does not seem to be running on vsock port" |
| 2a | of which kernel → `/sbin/init` | | 0.087 s | dmesg |
| 2b | of which systemd → journald | | 0.11 s | dmesg 0.200 |
| 2c | of which systemd → network-online (dockerd starts at boot) | | ~2.8-3.0 s *inferred* | dmesg 3.241 "Initializing XFRM netlink socket" = dockerd network init; docker.service is After=network-online.target, and cloud-init.service is Before=network-online.target |
| 2d | of which EFI + GRUB | | ~0.2-0.4 s *inferred* | boot.sh starts at kernel ~3.48 s (second cidata ISO mount), boot-done at host 53.03 → kernel t0 ≈ 48.9 |
| 3 | `usernet.ConfigureDriver` → `ResolveIPAddress`: `time.NewTicker(500 ms)` fires first after 500 ms, although the lease is already known | ~51.82→52.32 | 0.50 s fixed | code `pkg/networks/usernet/client.go`; ha.stdout `sshLocalPort` event 52.320 |
| 4 | Requirements 1-4 (SSH, user session, ControlMaster, guest agent) | 52.32→52.68 | 0.36 s | ha.stdout µs events |
| 5 | Requirement 5 "boot scripts finished": cloud-final → Lima `boot.sh` still running (data disk mount, `systemctl stop docker`, `systemctl stop containerd`, bind mounts, `mount -a`, `fstrim -a`?, `resize2fs`, `hostnamectl`) | 52.68→53.03 | 0.35 s (3 polls, 0.1/0.2 s backoff) | ha.stderr: boot-done empty twice, then IID |
| 6 | Colima after READY: ~18 sequential `lima …` (= `limactl shell`) calls: DNS (dpkg-query, mkdir, write, rm, write, restart dnsmasq), binfmt (2), docker provision (stat, **restart containerd**, write daemon.json, read host-gateway IP, write drop-in, **daemon-reload**, **restart docker**), docker start (systemctl start, `sudo docker info`, `docker info`); host `docker context inspect/create/use`; after "done": `limactl list` + `limactl show-ssh` for ssh_config | 53.03→55.x | ~2.0-2.9 s | last-start.log: 53 READY, 53 "provisioning", 54 "starting", 55 "done"; code `environment/vm/lima/lima.go`, `environment/container/docker/*.go`, `app/app.go` |
| 7 | Harness tail: `docker context use desktop-linux`, `docker --context colima-krun info`, grep in krunkit.log | | ~0.2 s *inferred* | `bench/restart-krun.sh` |

Sum: 0.6 + 1.0 + 3.05 + 0.5 + 0.36 + 0.35 + 2.4 + 0.2 ≈ 8.5 s (range 7.9-9.6), consistent with 9.1-9.5 s.

Coarse split: host-side Lima/Colima orchestration and harness ≈ 4.5-5 s, guest boot ≈ 3.4 s (to boot-done
~4.3 s after krunkit exec), of which cloud-init and the network-online chain are the largest guest part.

Facts that shape the ideas:

- **Every `limactl` invocation spawns the external driver** (`lima-driver-krunkit --inspect-status`) although the
  krunkit driver's `InspectStatus` returns `""` and Lima then falls back to PID files
  (`pkg/driverutil/vm.go`, `pkg/store/instance.go`). Colima makes ~20-25 limactl calls per start.
- **dockerd starts three times per boot, two are wasted.** systemd starts containerd + dockerd at boot (dmesg 3.24 s,
  on the root disk's empty `/var/lib/docker`; `krun-files.service` also has `Wants=docker.service`), Colima's
  `dependency` provision scripts stop both before bind-mounting the data disk, then Colima restarts containerd
  and docker on every start, whether or not the config changed.
- **Lima generates a new instance-id on every start** (`iid-<unix time>`, `pkg/cidata/cidata.go`), so cloud-init
  treats every boot as a first boot and runs all per-instance modules again, in 3-4 Python stages, on the
  critical path to sshd (cloud-init.service is before ssh/network-online) and to boot-done (Lima's `boot.sh` is
  a cloud-init per-boot script, i.e. runs in cloud-final).
- GRUB is already `GRUB_TIMEOUT=0`, `TIMEOUT_STYLE=hidden`, `RECORDFAIL_TIMEOUT=0`, `GRUB_TERMINAL=console`, no
  initramfs (`GRUB_FORCE_PARTUUID`) (`results/round7/upgrades.txt`). Nothing left to gain there.
- Lima's requirement loop in the fork already backs off from 0.1 s; gvproxy `wait_port` polls every 100 ms. Both
  are not worth more work.
- SSH over vsock is not used: Ubuntu 24.04 has systemd 255 (no vsock ssh generator), so the driver falls back to
  gvproxy forwarding. This costs the DHCP lease wait and phase 3.

## 2. Ideas, ranked by saving against maintenance cost

| Rank | Idea | Saving (est.) | Where | LoC | Maintenance / upstream | Risk |
|---|---|---|---|---|---|---|
| 1 | Check the leases at once in `ResolveIPAddress` (poll before the first tick, then every 100 ms) | 0.5 s fixed (phase 3) + ~0.2 s average in `WaitOpeningSSHPort` | lima fork, `pkg/networks/usernet/client.go` | ~5 | trivial, upstreamable (helps vz/qemu with user-v2 too) | none |
| 2 | Time the bench fairly: take `s` right before `colima start`, not before the extra stop/status, and keep the context switch outside | 0.4-0.8 s off the *measured* number, no product change | `bench/restart-krun.sh` / `round14-lib.sh` | ~5 | none | none; the old numbers become non-comparable, so note it |
| 3 | No dockerd at boot: `systemctl disable docker.service docker.socket containerd.service`; `krun-files.service` gets `After=docker.service` + `WantedBy=docker.service` instead of `Wants=`/`WantedBy=multi-user.target` | 0.2-0.6 s (the boot-time dockerd start competes with cloud-init; its stop in `boot.sh` is on the boot-done path) | guest, `install/files/provision.sh` | ~8 | low; Colima starts docker explicitly anyway. Also closes a race: socket activation (or krun-files' 5 s restart) can start dockerd between Colima's `systemctl stop docker` and the bind mount, on the root disk | guest `docker` before Colima provisioning fails (as intended) |
| 4 | Skip cloud-init on boots whose cidata `user-data` is unchanged: `/etc/cloud/cloud-init.disabled` + a small `krun-boot.service` (After=network.target local-fs.target) that runs Lima's per-boot launcher `/var/lib/cloud/scripts/per-boot/00-lima.boot.sh`; if the sha256 of `/mnt/lima-cidata/user-data` differs from the stored one, run the four `cloud-init` stages by hand first and store the new hash | 1.5-2.5 s *inferred* (most of the systemd → network-online → cloud-final chain; sshd only waits for networkd's DHCP) | guest, `provision.sh` | ~40 | medium: depends on the launcher path and on `boot.sh` being self-contained (it mounts cidata and reads `lima.env`/`param.env` itself). Check after every Lima update. Not upstreamable as is | config changes that only live in meta-data are missed (meta-data has only the instance-id); netplan, fstab, users and keys persist from the last real cloud-init run. Revert: delete the flag file |
| 4b | (instead of 4, cheaper but smaller) Trim cloud-init: `datasource_list: [NoCloud]`, module lists limited to what Lima's template uses (bootcmd, write_files, growpart, resizefs, mounts, set/update_hostname, update_etc_hosts, ca_certs, users_groups, ssh, timezone, scripts_per_boot, scripts_user, final_message) | 0.2-0.6 s *inferred* | guest, `/etc/cloud/cloud.cfg.d/99-…cfg` via provision.sh | ~20 | medium: Lima may start using another module | a dropped module that Lima later relies on fails silently |
| 5 | Colima: idempotent, batched post-start. One guest script for DNS + binfmt + docker provision; write files only when the content differs; `daemon-reload`/restart containerd only when a file changed; `systemctl start docker` (it is stopped by the dependency script) instead of restart; poll `docker info` in the guest every 0.1 s instead of `Retry(1 s)`; skip `generateSSHConfig` when the instance's ssh config did not change | 1.0-1.8 s (≈15 fewer limactl round trips at ~0.08-0.15 s each, one containerd restart, one daemon-reload) | colima fork: `environment/vm/lima/{lima,dns}.go`, `core/core.go`, `environment/container/docker/{docker,daemon,containerd}.go`, `app/app.go` | ~100-150 | medium-high drift: touches files upstream changes often; the "restart only on change" part is upstreamable on its own | a missed change detection leaves stale daemon config until the next restart; keep a `--force-provision` path |
| 6 | Lima: do not exec the external driver for `--inspect-status` when it has no custom status (driver declares it in `Info`, or skip when the hostagent PID file is live) | 0.3-0.8 s (25 × 10-30 ms Go process start, more on E-cores) | lima fork, `pkg/driverutil/vm.go` + krunkit driver `Info` | ~15-20 | low-medium; upstreamable as a perf fix for all external drivers | wrong status only if a future driver relies on the exec |
| 7 | Mask units that are not needed in a Docker VM, after checking which exist: candidates `snapd*` (cloud-config waits for `snapd.seeded`), `multipathd`, `ModemManager`, `apt-daily*.timer`, `unattended-upgrades`, `motd-news.timer`, `fwupd-refresh.timer`, `ua-timer`/`ubuntu-advantage`, `e2scrub_reap`, `pollinate`; restrict `systemd-networkd-wait-online` to `--interface=eth0` / `--any` | 0-1.0 s, unknown until `systemd-analyze` | guest, provision.sh | ~5 | low; masks survive package upgrades | security updates no longer arrive automatically if apt timers are masked (the lab already updates via install.sh) |
| 8 | Kernel cmdline `quiet` (systemd status and printk to ttyAMA0/tty1 stop) | <0.1 s *inferred* (kernel reaches init in 0.087 s already) | guest, provision.sh (`GRUB_CMDLINE_LINUX`) | 2 | none | less boot output in the serial log |
| 9 | Run Lima's `fstrim -a` (Colima system provision, every boot unless `/usr/sbin/fstrim` is a symlink) and `hostnamectl` only when needed | 0-1 s, unknown | colima fork (provision list) or guest symlink trick | ~3 | low | none; daily fstrim timer exists (provision.sh) |
| 10 | Direct kernel boot (skip EFI + GRUB): krunkit `--kernel/--cmdline` calling `krun_set_kernel` (libkrun supports PE+gzip, the Ubuntu arm64 vmlinuz format), Lima krunkit driver passes `images[].kernel`, provision.sh copies `/boot/vmlinuz-<kernel>` to the host after every kernel/DKMS change, cmdline `root=PARTUUID=… ro console=hvc0 apparmor=0` | 0.2-0.4 s *inferred* | krunkit patch (~50), lima driver (~30), provision.sh (~20) | ~100 | high: three forks touched; kernel file on the host must follow guest kernel upgrades; apt autoremove of the old kernel's modules breaks the boot (needs `apt-mark hold`) | loses GRUB fallback/recovery and the EFI variable store; stale kernel → no virtiofs module |
| 11 | Cache the cidata ISO / decompressed guest agent between starts | ~0.1-0.2 s *inferred* | lima fork | ~20 | medium | stale ISO if invalidation is wrong |

Not worth it: GRUB timeout (already 0), Lima requirement poll interval (already 0.1 s backoff, ≤0.1-0.2 s left),
SSH over vsock for this guest (needs systemd ≥256 or a hand-written vsock socket unit with per-connection `sshd -i`;
gains overlap with idea 1).

Plausible end state with 1-6: 9.2 s → ~4.5-5.5 s (measured with the fair harness). Docker VMM stays ahead
mainly because it boots a kernel directly into dockerd, without cloud-init, ssh and a host-side orchestrator.

Side finding (stop path, not start): about half of the stops in `driver.stderr.log` end with "Error during Start
signal: killed" exactly 30 s after "Received Stop request" (e.g. 03:42:14 → 03:42:44). The guest then needs ext4
journal recovery on vda1 and vdb1 and journald renames corrupted files (dmesg). Worth its own look: it adds 30 s
to every such stop/start cycle and risks data on the data disk.

## 3. Measurement plan (run once the VM is free)

Setup, in the lab root (`lab=…/vmm-lab`), with the bench helpers:

```bash
export R14_RESULTS=$lab/results/round15; mkdir -p "$R14_RESULTS"
. "$lab/bench/round14-lib.sh"
```

### 3.1 Host timeline with ms resolution

Trace every `limactl`/`lima`/`docker` call colima makes (shim first in PATH; same env as `krun_up`):

```bash
shim=$(mktemp -d); log=$R14_RESULTS/calls.log; : >"$log"
for c in limactl lima docker; do
  real=$(PATH=$lab/bin:$lab/lima/_output/bin:$PATH command -v $c)
  cat >"$shim/$c" <<EOF
#!/bin/sh
t0=\$(perl -MTime::HiRes=time -e 'printf "%.3f", time')
"$real" "\$@"; rc=\$?
echo "\$t0 \$(perl -MTime::HiRes=time -e 'printf "%.3f", time') $c \$*" | cut -c1-200 >>"$log"
exit \$rc
EOF
  chmod +x "$shim/$c"
done
krun_down
export DYLD_LIBRARY_PATH=$lab/lib KRUN_LAB_LIB=$lab/lib KRUN_HALT_POLL_US=0 KRUN_FS_NOTIFY=1 \
  KRUN_FS_ATTR_TIMEOUT_MS=60000 KRUN_FS_ENTRY_TIMEOUT_MS=60000 KRUN_FS_CACHE=always KRUN_FS_QUEUES=4 KRUN_BALLOON_REPLACE=1
s=$(mono)
PATH=$shim:$lab/notify-bin:$lab/bin:$lab/lima/_output/bin:$PATH colima start krun 2>&1 |
  python3 -u -c 'import sys,time;t=time.time();[print("%.3f %s"%(time.time(),l),end="") for l in sys.stdin]' >"$R14_RESULTS/colima-ts.log"
until docker --context colima-krun info >/dev/null 2>&1; do sleep 0.05; done; e=$(mono)
echo "start $(python3 -c "print('%.2f' % ($e - $s))")"
inst=~/.colima/_lima/colima-krun
cp "$inst/ha.stdout.log" "$R14_RESULTS/ha.stdout.json"
grep 'guest RAM: mapped' "$inst/krunkit.log" | tail -1 >"$R14_RESULTS/krunkit-t0.txt"
```

`calls.log` gives count and duration of every guest round trip; `colima-ts.log` phase boundaries in ms;
`ha.stdout.json` the hostagent events in µs.

### 3.2 Guest timeline

```bash
kssh 'echo $(date +%s.%N) $(cut -d" " -f1 /proc/uptime)'   # kernel t0 in host time = date - uptime
kssh systemd-analyze
kssh systemd-analyze blame --no-pager | head -40
kssh systemd-analyze critical-chain --no-pager cloud-final.service docker.service ssh.socket network-online.target
kssh sudo cloud-init analyze show; kssh sudo cloud-init analyze blame | head -40
kssh cloud-init --version; kssh systemctl list-units --no-pager 'cloud-init*'   # single-process cloud-init-main?
kssh journalctl -b -o short-monotonic --no-pager >"$R14_RESULTS/journal-boot.txt"
kssh journalctl -b -o short-monotonic --no-pager _SYSTEMD_UNIT=cloud-final.service >"$R14_RESULTS/boot-sh.txt"
kssh systemctl list-unit-files --state=enabled --no-pager; kssh systemctl list-timers --all --no-pager
kssh systemctl is-enabled docker.service docker.socket containerd.service krun-files.service
kssh dpkg -l snapd multipath-tools modemmanager unattended-upgrades pollinate 2>&1 | grep ^ii
kssh 'readlink /usr/sbin/fstrim; echo rc=$?'
```

Compute EFI + GRUB = kernel t0 (guest clock, synced by Lima's time sync before the call) minus the krunkit
"guest RAM: mapped" timestamp. `boot-sh.txt` times each Lima boot and provision script (Lima's own INFO lines
only have 1 s resolution).

### 3.3 Testing each idea reversibly

Per variant: 1 discarded warm-up start, then `for i in 1 2 3 4 5; do krun_up <label>-$i; done` (appends to
`$R14_RESULTS/start.csv`); compare medians against a baseline series taken the same session, same power source.
Run 3.1/3.2 once per variant that changes the guest chain.

| Idea | Apply | Revert |
|---|---|---|
| 1 | patch lima fork, `make -C lima` (output used via PATH in restart-krun.sh) | `git stash`, rebuild |
| 2 | variant of `krun_up` with `s=$(mono)` after `krun_down` and before a direct `colima start krun` | n/a (measurement only) |
| 3 | `kssh sudo systemctl disable docker.service docker.socket containerd.service` + krun-files drop-in | `enable`, remove drop-in, `daemon-reload` |
| 4 | `kssh sudo touch /etc/cloud/cloud-init.disabled` + unit + hash file | `rm` flag, `systemctl disable krun-boot` |
| 4b | drop-in `/etc/cloud/cloud.cfg.d/99-krun-fast.cfg` | `rm` it |
| 5, 6, 9, 11 | build colima/lima fork branch | switch back, rebuild |
| 7 | `kssh sudo systemctl mask <units>` | `unmask` |
| 8 | provision.sh adds `quiet` to `GRUB_CMDLINE_LINUX`, `update-grub` | remove, `update-grub` |
| 10 | only after 3.2 shows EFI + GRUB ≥ 0.5 s | |

Unknown until measured: EFI + GRUB duration, the split of the ~3 s systemd → network-online chain between
cloud-init stages, networkd DHCP and other units, whether snapd/multipathd exist in the image, whether
`fstrim -a` runs on every boot, the per-call cost of `limactl shell`, and how long the boot-time dockerd stop takes.
