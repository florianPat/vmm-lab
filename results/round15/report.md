# Round 15 report


Scripts `bench/round15-*.sh` (`round15-lib.sh` harness, `round15-series.sh` warm-up + 5 starts, `round15-guest.sh`
reversible guest variants, `round15-build-lima.sh`, `round15-phases.py`); data in `results/round15/` (`start.csv`,
`stop.csv`, `phases.csv`). Start time = `colima start` until `docker info` answers; stop, status checks and the context
switch are outside the timed window, so the numbers are ~0.4 s lower than round 14's for the same setup. Lab profile
(11 vCPU, 8 GiB). Variants are cumulative in table order, each one warm-up plus 5 starts, median.

### Timeline of a warm start

| Phase | Baseline (s) | Round 15 (s) | Source |
|---|---|---|---|
| to krunkit "guest RAM mapped" (colima/limactl checks, cidata ISO, usernet, driver, krunkit exec) | 1.29 | 1.28 | `phases.csv` |
| EFI + GRUB | 0.24 | 0.24 | guest `date` minus `/proc/uptime` vs. krunkit.log |
| kernel to `/sbin/init` | 0.09 | 0.09 | `systemd-analyze` |
| guest userspace to `graphical.target` | 3.47 | 1.47 | `systemd-analyze` |
| of which `systemd-networkd-wait-online` (waits for IPv6 link-local; gvproxy has no IPv6) | 1.73 | 0.02 | blame, critical-chain |
| of which networkd start (networkd, timesyncd and binfmt start at ~0.44 s and all finish at ~1.25 s; cause open) | 0.78 | 0.81 | journal `short-monotonic` |
| cloud-init stages before sshd (local, network, config) / cloud-final (Lima boot scripts) | 0.65 / 0.86 | 0.65 / 0.87 | critical-chain |
| usernet `ResolveIPAddress` after sshd is reachable | 0.50 | 0.003 | krunkit.log vsock probe vs. hostagent `sshLocalPort` |
| to hostagent "ssh port" / "running" (all requirements incl. boot-done) | 4.72 / 6.00 | 3.18 / 4.27 | `phases.csv` |
| Colima after READY (DNS, binfmt, docker provision and start) | 3.70 | 2.36 | call-timing shim |
| limactl/lima calls per start; containerd/docker restarts + daemon-reload | 71; 3 | 61; 0 | call-timing shim |
| one `limactl shell` round trip | 0.078 | 0.060 | call-timing shim |
| **total, median of 5** | **8.81** | **6.31** | `start.csv` |

Settled open questions: cloud-init 26.1 runs as the four classic units; snapd, multipath-tools, ModemManager,
unattended-upgrades, pollinate and fwupd are not installed (nothing on the boot path to mask); Colima's `fstrim -a`
runs on every boot but off the critical path; EFI + GRUB is 0.24 s; the boot-time dockerd start/stop costs ~0.2 s.

### Ideas

| Idea | Saving (median of 5) | Cost | Risk | Verdict |
|---|---|---|---|---|
| 1 Lima usernet: check the DHCP leases at once, then every 100 ms | phase 0.50 -> 0.003 s; total unchanged at first (8.81 -> 8.94) because the start then waited for boot-done instead; pays off with the faster guest | Lima, 11 lines, upstreamable | none | adopt |
| 6 Lima: no external-driver `--inspect-status` exec while host agent and driver PIDs are live | 0.84 s with a test hack that always skipped it; 0.35 s for the final version (6.66 -> 6.31) | Lima `pkg/store`, 9 lines, upstreamable | a future driver with a custom status other than Running while both processes live | adopt |
| 5-light Colima: write daemon.json / docker drop-in only when changed, restart containerd/docker only then, 100 ms polls | 0.48 s (8.94 -> 8.46) | Colima, 3 files, ~40 lines, upstreamable | a hand edit in the guest is not overwritten unless Colima's content differs | adopt |
| 3 no containerd/docker/docker.socket at boot, krun-files `WantedBy=docker.service` | ~0.2 s (with 7: 8.46 -> 8.24) | `provision.sh`, 5 lines | `docker` in the guest before Colima starts it fails (intended) | adopt |
| 7 wait-online `--ipv4`, cfg80211 blacklist | 0 (reverting it changed nothing) | | | drop |
| 7b eth0 `LinkLocalAddressing=no`, `IPv6AcceptRA=no` | 1.44 s (8.24 -> 6.80) | `provision.sh`, 3 lines | no IPv6 link-local in the VM (unused) | adopt |
| 4b trim cloud-init modules | not measured; est. <= 0.3 s of the 0.65 s cloud-init stages before sshd | ~20 lines, drifts with Lima | silent breakage | later |
| 4 skip cloud-init on unchanged boots | on paper ~1.0-1.5 s | ~40 lines, tied to Lima's boot script layout | config drift | later |
| 10 direct kernel boot | on paper <= 0.24 s (measured EFI + GRUB) | three repos | no GRUB fallback | drop |

### Stop path

About every `colima stop` within ~2 minutes of a boot ended with `signal: killed` after exactly 30 s, followed by ext4
journal recovery and corrupted journald files. The driver side works (REST `Stop`, the guest sees the reboot key,
systemd shuts down, PSCI reset, krunkit exits). The guest hung in shutdown on `lima-guestagent.service`: its SIGTERM
handler calls gRPC `GracefulStop`, which waits for a server connection whose HTTP/2 handshake never completes (the
host agent opens a vsock connection right after boot); gRPC's default connection timeout is 120 s. A goroutine dump of
the stuck agent shows only the handshake reader. Fix in Lima: `grpc.ConnectionTimeout(5*time.Second)` (3 lines).
Before: 5/5 baseline stops killed (32.1 s). After: 51 lab stops and 10 install-test stops, none killed (2.2-5.0 s; a
stop within 5 s of a boot waits for the handshake timeout), no ext4 recovery, no corrupted journal files. The EFI
partition of a VM that was killed before keeps its FAT dirty bit; one-time repair in the guest:
`sudo umount /boot/efi && sudo fsck.vfat -a /dev/vda15 && sudo mount /boot/efi`.

### Adopted

- Lima `lab/round15` (from `lab/all-fixes`): usernet lease check, guest agent handshake timeout, status exec skip.
- Colima `lab/round15` (from `lab/all-fixes`): containerd/docker restarted only on config change, 100 ms polls.
- `install/files/provision.sh`: no docker/containerd at boot, krun-files pulled in by docker.service, eth0 without
  IPv6 link-local; plus round 14b: `compact_memory` in krun-mem-trim, `OnBootSec=3min`.
- `install/files/krunkit`: `offloading=true` on virtio-net (round 14b).
- `install/install.sh`: the 15 GiB free-space check applies only to a new profile (a re-run failed on a nearly full
  disk although it needs no new space).
- `install/build-bundle.sh` pins the `lab/round15` commits. The lab profile got the same guest changes and runs the lab
  Lima/Colima trees built from `lab/round15`.

End-to-end install test (throw-away profile, 4 vCPU, 4 GiB): install, all checks ok, second run without a restart,
`docker run`, krun-files mount with a test volume, uninstall. The installed krunkit runs with
`virtio-net,...,offloading=true`; krun-mem-trim contains `compact_memory`, its timer has `OnBootSec=3min`.

| Start (median) | |
|---|---|
| krun, round 14 harness | 9.1-9.5 s |
| krun, round 15 baseline (fair harness) | 8.81 s |
| krun, round 15, lab profile | 6.31 s |
| krun, round 15, installed bundle (4 vCPU, 4 GiB) | 5.86 s |
| Docker VMM (round 14, not re-measured) | 2.75-3.7 s |

Left: ~1.3 s on the host before krunkit runs, an unexplained ~0.8 s guest stall between 0.44 and 1.25 s, cloud-init
plus Lima's boot scripts (~1.5 s), and Colima's ~25 guest commands after READY (~2.4 s).
