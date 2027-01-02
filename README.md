# Packlama: free Docker for the Mac

Packlama is a small Linux VM tuned for project files, plus the app [ColimaUI](https://github.com/florianPat/colima-ui) that
sets it up. This repository holds the VM package (Colima, Lima, krunkit and a patched libkrun), every measurement and the
website in `site/`.

Apple Silicon and macOS 27.3 or newer.

## How fast is it?

The same project folder on the Mac, the tool once directly on the Mac and once in a container (round 37, M3 Pro):

| Test | Mac | container | factor |
| --- | --- | --- | --- |
| `npm install` | 2.36 s | 3.50 s | 1.48 |
| delete `node_modules` | 3.19 s | 3.49 s | 1.10 |
| Vite dev server, warm | 1.34 s | 1.57 s | 1.17 |
| Vite build | 1.61 s | 2.08 s | 1.29 |
| TYPO3 `cache:flush` | 1.00 s | 0.89 s | 0.90 |
| TYPO3 first page after the flush | 0.25 s | 0.25 s | 1.00 |

Against OrbStack 2.3.2 (rounds 32 to 34, 39 and 41, bold leads by more than 5 %):

| Test | Packlama | OrbStack |
| --- | --- | --- |
| `npm ci`, 27,000 files | **2.78 s** | 3.02 s |
| delete `node_modules`, 27,000 files | **2.60 s** | 2.87 s |
| start until `docker run` works (round 41) | 4.88 s | **0.65 s** |
| HTTP requests, 16 in parallel (round 41) | 43,400/s | **69,300/s** |
| download from a container (round 41) | 3.5 GB/s | **6.0 GB/s** |
| idle CPU (round 41) | 1.33 % | **0.58 %** |
| small writes to a volume, each with `fsync` (round 42, see there for the risk) | **25,000/s** | 2,800/s |
| memory at rest, caches emptied (round 39) | 839 MB | **481 MB** |

OrbStack was not measured again in round 41; its start, network and CPU values are from round 32, on battery.

Against Docker Desktop with Docker VMM: round 18. The numbers come from one Mac and from several builds; each round below
names its build and conditions.

## Install

**With the app:** download the `.dmg` from the [ColimaUI releases](https://github.com/florianPat/colima-ui/releases/latest),
open ColimaUI and choose "Set up". It installs the VM, copies your data from Docker Desktop or Colima if you like, and updates
both later. Going back and uninstalling are in Settings, Updates.

**In the terminal:** you need the docker CLI and about 15 GB of free space. Everything goes into `~/.krun-lab`; Homebrew's Colima,
Docker Desktop and your other profiles stay as they are. Compare the sha256 with the one in the
[release notes](https://github.com/florianPat/vmm-lab/releases/latest):

    cd ~/Downloads
    curl -fLO "$(curl -fsSL https://api.github.com/repos/florianPat/vmm-lab/releases/latest |
      grep -o 'https://[^"]*/krun-lab-[0-9.-]*\.tar\.gz' | head -1)"
    shasum -a 256 krun-lab-*.tar.gz
    tar -xzf krun-lab-*.tar.gz && cd krun-lab-*/
    ./install.sh                      # options: --cpus N --memory GiB --disk GiB --no-activate --no-autostart

This creates the Colima profile `krun` with the docker context `colima-krun` and makes it the current context, so
`docker` and Docker Compose use it. The VM starts again at every login.

**Daily use**:

    ~/.krun-lab/bin/krun-colima start -p krun     # stop -p krun, status -p krun
    ~/.krun-lab/bin/krun-colima stop -p krun
    ~/.krun-lab/bin/krun-colima start -p krun --cpu 6 --memory 12   # after a stop; kept for later starts

Use only `krun-colima` for this profile, not Homebrew's `colima`. Autostart off or on again:
`~/.krun-lab/bin/krun-autostart off -p krun`.

**Move your data from Homebrew Colima** (volumes, images, containers; Colima 0.9+ with vz or krunkit clones the disk
in seconds, older ones copy). Both VMs must run; the Homebrew profile is stopped and left unchanged:

    colima start                                          # Homebrew profile default; colima:NAME for another
    ~/.krun-lab/bin/krun-migrate --from colima --dry-run
    ~/.krun-lab/bin/krun-migrate --from colima

From Docker Desktop: `krun-migrate` without `--from`, see "Switching from Docker Desktop" in install/README.md.
Stop projects on the old engine that use ports 80 and 443 before you start them on krun: only one engine can have a port.

**Update**: download the new release and run its `install.sh` again; it keeps your data and settings and restarts
the VM. **Go back** to the previous engine: `~/.krun-lab/bin/krun-unconfigure -p krun` (data stays).
**Uninstall**: `~/.krun-lab/uninstall.sh --profile krun --yes` (deletes the VM with its containers and volumes).

## Repositories

| Repository | Content |
| --- | --- |
| [florianPat/libkrun](https://github.com/florianPat/libkrun) | `fix/*`, `feat/*` branches per change; `lab/round*` combine them (current: `lab/round42`) |
| [florianPat/colima](https://github.com/florianPat/colima), [florianPat/lima](https://github.com/florianPat/lima) | `fix/*` branches, combined in `lab/all-fixes` |
| [florianPat/virtiofs-poll](https://github.com/florianPat/virtiofs-poll) | patched guest virtiofs module (DKMS) |
| [florianPat/krun-notify-agent](https://github.com/florianPat/krun-notify-agent) | guest agent for host change notifications |
| [florianPat/colima-ui](https://github.com/florianPat/colima-ui) | the app, a fork of ColimaUI |
| this repository | lab notes, benchmark scripts and results, `install/` bundle for other Macs (built tarball under Releases) |

Not included here: the separate repositories above, the benchmark app (a TYPO3 + Symfony web app run with Lando), large
test data and built binaries.

## Licence

Apache License 2.0, see `LICENSE`. The kernel module in `guest/krun-idle` is GPL-2.0, and the bundled programs keep their own
licences (`install/README.md`).

## Background

The lab started on 12 December 2026 as a comparison of Colima, Lima and krunkit with Docker VMM: MacBook with Apple Silicon,
11 cores and 36 GiB; Docker Desktop 4.102; Colima profiles `vz` and `krun`, each 11 CPU / 8 GiB. Later rounds name their own setup.

## Layout

| Path | What |
| --- | --- |
| `colima/`, `lima/`, `libkrun/`, `krunkit/` | upstream clones with local fix branches |
| `bin/colima` | symlink to the Colima build from `colima/` |
| `lib/libkrun.1.dylib` | lab libkrun (branch `lab/final`, staged by `bench/stage-lib.sh`), loaded by Homebrew krunkit via `DYLD_LIBRARY_PATH` |
| `corpus/cms` | APFS clone of the benchmark app's `app/cms` (215k files) |
| `app/` | APFS clone of the benchmark app; Lando app renamed for the bench, without node/deployer. Names, paths and URLs come from `bench/local.env` (untracked, defaults in `bench/app.sh`) |
| `bench/` | scripts, see below |
| `site/` | the website; `npm ci && npm run build` writes it to `site/_site`, this README becomes its "Lab notes" page |
| `results/` | CSV and JSON output; raw logs, samples and profiles named below stay local and are not in git |
| `guest/virtiofs-poll/` | git repo: Ubuntu 7.0.0-56 `virtio_fs.c` as an out-of-tree module with `poll_us` and `/dev/virtiofs-notify` |
| `guest/notify-agent/` | git repo: guest agent forwarding host change notifications (vsock 1030) to `/dev/virtiofs-notify` |
| `notify-bin/krunkit` | krunkit wrapper adding the notification vsock port; first in PATH only with `KRUN_FS_NOTIFY=1` |
| `app-storm/` | APFS clone of `app/` for the `git checkout` storm |
| `inotify-test/` | scratch dir for the visibility and storm probes |

## Scripts

- `krun.sh start [--cpu N] [--memory GiB] | stop | status | <colima command>` daily use: runs the installed release's colima (`~/.krun-lab/bin/krun-colima`) on the `krun` profile, so the daily VM is exactly what colleagues install. Update it with `install.sh` of a new bundle.
- `bench/restart-krun.sh lab|brew` restarts the `krun` profile with the lab or the Homebrew libkrun Lab checkout in `~/.colima` (or `COLIMA_HOME`), for experiments, not the daily VM.
  Lab knobs: `KRUN_FS_ATTR_TIMEOUT_MS`, `KRUN_FS_ENTRY_TIMEOUT_MS`, `KRUN_FS_CACHE=never|auto|always`.
- `bench/bench-fs.sh <context> <label>` find/grep/stat on the bind-mounted corpus.
- `bench/lando-on.sh <context> <lando args>` runs lando in `app/` against that engine: with `DOCKER_HOST` when the
  installed Lando follows it (round 10), otherwise by switching the docker context for the run and back to
  `desktop-linux` on exit. Own proxy cache key and ports 18080/18443, so the Docker Desktop Lando keeps 80/443.
- `bench/lando-setup.sh` first start + timed DB import; `bench/lando-bench.sh` the app workload;
  `bench/micro.sh` CPU, syscall, FUSE and HTTP micro tests.
- `bench/run-all.sh <label>` restart with the given `KRUN_*` knobs, then micro, bench-fs, lando-bench and
  `bench/pause-bench.sh` (requests after a 3 s pause). `bench/lat.sh <label>` per-op latency,
  `bench/findtest.sh` cold/warm find in the guest, `bench/correctness.sh` guest/host coherence checks.
- `bench/longrun-watch.py` checks the running daily VM (a LaunchAgent starts it every 5 minutes): memory, open files,
  kernel messages, clock, file exchange in both directions, and checksums of mounted project files on both sides.
  `--report` sums up `results/longrun/watch.csv`.
- `bench/stage-lib.sh` copies the current libkrun release build to `lib/`.
- `bench/guest-kernel.sh <uname -r>` default guest kernel from the next boot on.
- `bench/visibility.sh <ctx> <label>` how long host changes take to show in a container (`SETTLE=15` with
  Colima's mountInotify, so its watcher has picked up the volume). `bench/storm.sh <ctx> <label>`
  `git checkout -f develop` in `app-storm/`, stale files by md5 in a container after 1/5/15/65 s.
  `bench/inplace-storm.sh <label> [n]` rewrites n files in place on the host, counts how many the guest
  still stats with the old size. `bench/parallel.sh <label>` parallel load (8 lat loops, `xargs -P 8 grep`,
  80 API requests 8 at a time).
- More lab knobs (branch `lab/notify`): `KRUN_FS_QUEUES=n` request queues, `KRUN_FS_NOTIFY=1` for
  `restart-krun.sh` turns on host change notifications.

Run loops under bash, not zsh: zsh does not word-split `$var`.

## Build notes

- libkrun 1.19 without GPU and init blob:
  `LIBCLANG_PATH=/Library/Developer/CommandLineTools/usr/lib DYLD_FALLBACK_LIBRARY_PATH=$LIBCLANG_PATH cargo build --release -p libkrun --no-default-features --features blk,net`,
  then copy to `lib/libkrun.1.dylib`, set its id to the Homebrew path, `codesign -f -s -`.
- Format libkrun with `cargo fmt -p krun-devices`, not on single files (wrong edition).
- Lima: `make binaries` plus `make additional-drivers ADDITIONAL_DRIVERS=krunkit`.

## FUSE round trips (libkrun 1.19, lab/no-open)

All runs with `KRUN_FS_ATTR_TIMEOUT_MS=1000 KRUN_FS_ENTRY_TIMEOUT_MS=60000 KRUN_FS_CACHE=always`.
Branches, each on its own base so they can be reviewed apart:

| Branch | Change |
| --- | --- |
| `fix/macos-opendir-cache-dir-1.19` | dirs get `CACHE_DIR`, and `KEEP_CACHE` under Always (opendir no longer drops the readdir cache) |
| `feat/macos-virtiofs-no-opendir-1.19` | under Always, OPENDIR replies ENOSYS: Linux stops sending OPENDIR/RELEASEDIR, readdir runs without handle from a per-inode snapshot |
| `feat/macos-virtiofs-noflush-readonly-1.19` | `FOPEN_NOFLUSH` for read-only opens: no FLUSH round trip on close() |
| `fix/macos-virtiofs-estale-1.19` | ESTALE instead of ENOENT when an inode's volfs path is gone, so Linux re-looks up a directory replaced on the host |
| `lab/no-open` | all of the above plus the `KRUN_FS_*` knobs; what `lib/` holds |

micro.sh (s):

| Test | Docker VMM | vz | krun knobs only | + cache-dir fix | + no-opendir | + noflush |
| --- | --- | --- | --- | --- | --- | --- |
| scandir_bind_2k | 0.015 | 0.387 | 0.423 | 0.139 | 0.016 | 0.017 |
| open_read_bind_20k | 0.813 | 3.409 | 2.167 | 2.146 | 2.129 | 1.375 |
| stat_bind_200k | 0.196 | 0.314 | 0.320 | 0.291 | 0.307 | 0.291 |
| http_static_x50 (Symfony dev) | 4.7 | 10.4 | 10.4 | 7.8 | 5.7 | 5.7 |

Benchmark app via Lando (s, medians where named):

| Test | Docker VMM | vz | krun stock | krun-final (cache-dir fix) | + no-opendir | + noflush |
| --- | --- | --- | --- | --- | --- | --- |
| lando_start | 6.26 | 5.29 | 18.0 | 17.2 | 5.24 | 5.22 |
| typo3_cache_flush | 4.45 | 5.83 | 30.5 | 5.97 | 5.84 | 6.59 |
| fe_first_after_flush | 0.49 | 1.54 | 3.56 | 1.50 | 1.41 | 1.47 |
| fe_warm | 0.058 | 0.070 | 0.351 | 0.069 | 0.069 | 0.061 |
| be | 0.90 | 0.99 | 1.36 | 0.99 | 0.99 | 0.98 |
| symfony_cache_clear | 7.74 | 9.44 | 26.0 | 9.93 | 9.73 | 9.58 |
| api_first | 0.44 | 1.57 | 4.38 | 1.29 | 1.50 | 1.08 |
| api_warm | 0.067 | 0.186 | 2.18 | 0.114 | 0.091 | 0.092 |
| composer dump-autoload | 5.28 | 6.99 | 22.75 | 7.18 | 8.00 | 7.14 |
| typo3_list | 0.78 | 1.24 | 1.73 | 1.15 | 1.20 | 1.22 |

bench-fs on the corpus: find cold 13.0, find warm 12.1, grep warm 4.5, php_like_stat 1.04 (no change from
no-opendir/noflush; find/grep are bound by getattr/lookup revalidation with attr=1s).
`lando_start` 17 s before was with containers left running (stop + start); these runs started stopped.

`sample` of krunkit during a scandir loop shows no FUSE work at all after no-opendir; during an
open/read loop no FLUSH (`results/sample-krun-*-no*.txt`).

Guest checks on the final build: host-created file visible after <1 s; `touch -d` on a bind-mounted dir;
mkdir/rename/rm -rf in the guest; append and truncate; `find` count equals the host (232,207 entries);
partial listing (`ls | head`), host add/remove and 8 parallel listings of a 3,000-file dir all
consistent. With entry=60s and without the ESTALE fix, a directory removed and recreated on the host
read as ENOENT in the guest for up to 60 s; with it, the guest sees the new directory at once. Still
stale: a process whose cwd is the replaced directory (as on a local fs; errors are ESTALE now).

Not done: no_open for files. The server advertises ATOMIC_O_TRUNC, so without OPEN an O_TRUNC is lost;
O_APPEND would rely on the guest's possibly stale size; open() would stop failing with EACCES for files
the host refuses. Not worth one round trip per open.


## Request latency (libkrun 1.19, lab/final)

`tools/lat.c` (static Linux binary `tools/lat-linux-arm64`, `bench/lat.sh <label>`) times single FUSE
operations in the guest on `lat/`. `getattr` uses `statx(AT_STATX_FORCE_SYNC)`, so every call is a round
trip. `KRUN_FS_PROFILE=1` (branch `lab/profile`, `lab/final-profile`) logs every 5 s: notify-to-worker
wake, server time per opcode, used-ring signal time, vCPU WFI sleeps.

Where a GETATTR went (p50, µs, attr 1 s / entry 60 s / always):

| Part | lab/no-open | lab/final |
| --- | --- | --- |
| guest round trip | 42 | 17 |
| vCPU MMIO exit + eventfd + worker wake | 7 | 0 (worker polls) |
| server (host lstat on volfs, ~1.4 µs, plus bookkeeping) | 4-6 | 5 |
| used ring + interrupt | 1-2 | 1 |
| rest: halted vCPUs woken by the reply interrupt (SPI to vCPU 0) and the wakeup IPI | ~28 | ~11 |

Docker VMM, same binary in a container: getattr 6, lookup_missing 9, open_close 29 µs.
Evidence for the "rest": with the in-kernel GIC and worker polling, the probe pinned to the IRQ's vCPU 0
took 14 µs, on vCPU 5 29 µs; with busy loops keeping both vCPUs out of WFI, 11.5 and 15.4 µs
(`results/lat-affinity-poll50.txt`). With the in-kernel HVF GIC a halted vCPU sleeps inside
`hv_vcpu_run` (the userspace WFI path saw 0 waits), so the VMM cannot poll there.

Per-op latency, p50 µs (`results/lat-*.txt`):

| Op | Docker VMM | lab/no-open | + worker poll | + userspace GIC + halt poll | + ro fd cache (lab/final) |
| --- | --- | --- | --- | --- | --- |
| getattr | 5.8 | 46.2 | 37.2 | 17.8 | 17.4 |
| lookup_missing | 9.0 | 45.1 | 36.8 | 19.2 | 19.0 |
| statfs | 20.1 | 44.7 | 29.0 | 17.2 | 17.0 |
| open_close | 28.9 | 51.7 | 35.6 | 28.9 | 15.9 |
| open_read_close | 27.8 | 52.2 | 36.2 | 29.0 | 16.2 |

Host syscalls (`tools/hostlat.c`, `results/hostlat.txt`): open+close 12 µs, dup+close 0.34 µs, lstat 1.1-1.4 µs, fstat 0.38 µs.
Idle CPU of krunkit: 1.5% of a core with the in-kernel GIC, 3.5% with halt polling (50 µs).
Poll windows of 20, 50 and 200 µs gave the same p50; 20 µs had worse p90/p99.

New branches (each on a 1.19 base, `lab/final` = `lab/no-open` plus all four):

| Branch | Change |
| --- | --- |
| `feat/virtiofs-worker-poll-1.19` | worker keeps polling the request queue for 50 µs before it sleeps |
| `feat/hvf-halt-poll-1.19` | userspace GICv3 unless nested virt is on; a halted vCPU spins 50 µs for an interrupt before it sleeps |
| `feat/macos-virtiofs-ro-fd-cache-1.19` | read-only opens dup a per-inode fd (4096 max, FIFO); dropped on forget or when the file has no links left |
| `feat/macos-virtiofs-readdirplus-always-1.19` | under Always, no READDIRPLUS_AUTO: every READDIR carries attributes, no LOOKUP per name |

Lab-only: `lab/profile` (profiling, `KRUN_FS_POLL_US`, `KRUN_GIC=user`, `KRUN_HALT_POLL_US`),
`lab/fast` (+ fd cache, `KRUN_FS_RDPLUS=always`), `lab/final-profile` (lab/final + profiling).

Cold `find` in the guest without a container (`bench/findtest.sh`, `results/findtest-rdplus.txt`):
READDIRPLUS_AUTO median 6.6 s, always 5.0 s; warm 5.0 s both.

### Results (s)

micro.sh / bench-fs:

| Test | Docker VMM | vz | lab/no-open | lab/final | lab/final attr 60 s |
| --- | --- | --- | --- | --- | --- |
| scandir_bind_2k | 0.015 | 0.387 | 0.017 | 0.018 | 0.016 |
| open_read_bind_20k | 0.813 | 3.409 | 1.375 | **0.394** | 0.389 |
| stat_bind_200k | 0.196 | 0.314 | 0.291 | 0.297 | 0.297 |
| http_static_x50 | 4.7 | 10.4 | 5.7 | 5.3 | 4.7 |
| find_cold | 5.0 | 21.3 | 13.0 | **5.6** | 9.9 |
| find_warm | 5.5 | 21.6 | 12.1 | 5.8 | 1.2 |
| grep_warm | 2.2 | 4.6 | 4.5 | 4.6 | 1.5 |
| php_like_stat_10k | 0.93 | 1.04 | 1.04 | **0.65** | 0.34 |

Benchmark app via Lando:

| Test | Docker VMM | vz | lab/no-open | lab/final | lab/final attr 60 s |
| --- | --- | --- | --- | --- | --- |
| lando_start | 6.26 | 5.29 | 5.22 | 5.62 | 5.28 |
| typo3_cache_flush | 4.45 | 5.83 | 6.59 | 5.33 | 4.59 |
| fe_first_after_flush | 0.49 | 1.54 | 1.47 | 1.01 | 0.87 |
| fe_warm | 0.058 | 0.070 | 0.061 | **0.054** | 0.058 |
| be | 0.90 | 0.99 | 0.98 | 0.91 | 0.92 |
| symfony_cache_clear | 7.74 | 9.44 | 9.58 | 8.73 | 8.18 |
| api_first | 0.44 | 1.57 | 1.08 | 0.93 | 0.79 |
| api_warm | 0.067 | 0.186 | 0.092 | 0.075 | 0.069 |
| fe after 3 s pause | 0.045 | | | 0.076 | 0.046 |
| api after 3 s pause | 0.062 | | | 0.134 | 0.069 |
| composer dump-autoload | 5.28 | 6.99 | 7.14 | 6.32 | 5.17 |
| typo3_list | 0.78 | 1.24 | 1.22 | 1.11 | 0.98 |

`bench/pause-bench.sh` sleeps 3 s before each request (median of 6), so attributes have expired as in
a save-and-reload loop. A paused API request sends about 3,150 GETATTR, 48 LOOKUP, 14 OPEN and no READ
(`KRUN_FS_PROFILE`). Docker VMM does not slow down after a pause; krun with attr 60 s matches it, which
is the ceiling host change notifications (`docs/host-notifications.md`) would reach. attr 60 s is not
safe for real work. Single runs: find_cold 9.9 s with attr 60 s is one sample after boot, not a regression
we could reproduce.

Coherence checks on lab/final, attr 1 s (`bench/correctness.sh`, `results/correctness-final2.txt`): host-
created file visible at once; `touch -d` on a dir; mkdir/rename/rm -rf in the guest; append and truncate;
a file replaced on the host by rename seen after 2 ms (the fd cache drops fds of unlinked files);
in-place rewrite seen after 0.3 s; dir removed and recreated on the host seen after 0.7 s; read of a
host-deleted file fails with ENOENT; `find` counts equal (232,207).

Not done:
- getattrlistbulk for READDIRPLUS: on the corpus, 3.8 µs per entry against 6.4 µs for readdir+fstatat
  and about 9 µs for lstat through volfs (`tools/bulk.c`, `tools/walk.py`). With always-READDIRPLUS
  the cold find is 5.0 s, of which host lstat is about 2 s; bulk would save about 1 s, and its
  attributes would have to match lstat exactly (sizes of dirs, blocks), or the guest drops its caches.
- Multiqueue: the guest kernel 6.8 uses only the first request queue (`/* TODO multiqueue */` in
  `virtio_fs.c`); 6.11+ maps CPUs to queues. Ubuntu's `linux-generic-hwe-24.04` (7.0) is in the guest's
  apt sources. libkrun would need one worker thread per queue sharing the server. It helps parallel
  request streams only; our benchmarks are serial, and one worker serves a GETATTR in ~5 µs.
- DAX: krunkit passes `shm_size` 0; the guest kernel has `CONFIG_FUSE_DAX=y`. Every SETUPMAPPING costs
  an open (12 µs), mmap, a message to the VMM thread and `hv_vm_map`. The workloads send no READ once
  warm (page cache with KEEP_CACHE), so there is nothing for DAX to save.
- Guest-side polling: Docker VMM's guest (linuxkit 7.0.14) has `virtiofs.poll_us`; a public patch with the
  same idea: https://github.com/arcboxlabs/kernel/pull/17. Host-side polling alone bottoms out at about
  11-15 µs (busy-vCPU experiment); the rest is the guest's interrupt, workqueue and wakeup path, which only
  a guest that spins on the used ring avoids. That needs our own guest kernel.

## Round 3: kernel 7.0, mountInotify, multiqueue, guest polling, host notifications (2026-12-13)

All rows lab/final (or `lab/notify`, which is lab/final with the two new features off by default),
attr 1 s / entry 60 s / always unless stated. The guest runs Ubuntu HWE `7.0.0-44-generic`
(`linux-generic-hwe-24.04`): virtiofs stays a module, FUSE built in, krunkit EFI/GRUB boot unchanged.
Rollback to 6.8: `bench/guest-kernel.sh 6.8.0-117-generic`, the 6.8 kernel is still installed.

### Kernel 7.0 against 6.8

| Test | lab/final 6.8 | lab/final 7.0 |
| --- | --- | --- |
| getattr p50 µs | 17.4 | 16.6 |
| open_close p50 µs | 15.9 | **30.1** |
| open_read_bind_20k | 0.394 | **0.713** |
| find_cold | 5.6 | 7.1-11.8 |
| find_warm / grep_warm | 5.8 / 4.6 | 5.9 / 4.6 |
| fe_warm / api_warm | 0.054 / 0.075 | 0.057 / 0.080 |
| api after 3 s pause | 0.134 | 0.139 |

- open_close doubles: 7.0 sends RELEASE synchronously on virtio-fs (`fuse_file_put(ff, fc->auto_submounts)`
  in `file.c`; virtiofs sets `auto_submounts`), so every close waits for a second round trip.
- find_cold: same READDIRPLUS count, but host time per call 2-2.5x the 6.8 boot (profile 9.9 s against
  4.0 s). Not explained; 7.0 asks for up to 32 KiB per READDIRPLUS instead of a page.
- After data was read, the next open of each file sends one GETATTR (atime invalidated); later opens none.

### Colima mountInotify (lab Colima with #1643), attr 60 s

What it does (`daemon/process/inotify`): watches the bind-mount sources of running containers, only
`Write` events on files (no create, delete, rename, dirs), at most 50 paths per 500 ms (the rest is
dropped), and per event two SSH execs into the guest: `stat`, then `chmod` + append-nothing, whose
SETATTR reply refreshes the guest's attributes.

Visibility in a container, seconds incl. ~0.07 s `docker exec` (`results/visibility.csv`):

| Case | attr 1 s | attr 60 s | attr 60 s + inotify | attr 60 s + notify (below) |
| --- | --- | --- | --- | --- |
| modify file in place | 1.03 | 60.0 | 0.21 | **0.09** |
| create / delete file, create / rename dir | 0.07 | 0.07 | 0.07 | 0.07 |

Only in-place changes go stale: names are not cached negatively and READDIRPLUS refreshes a directory.
Opening a file refreshes its attributes and pages too; what stays stale is `stat` without open, which is
what PHP's opcache does. The `git checkout` storm (416 files) had 0 stale files after 1 s in every
configuration, because git replaces files (new inodes). The in-place storm (`inplace-storm.sh`, 2000
files) had 2000 stale after 1 and 5 s with attr 60 s, 0 after 65 s. inotify cost nothing measurable in
`run-all` (52 events synced during the run); api_warm 0.071 either way.

Hazard with entry 60 s: `rm -rf dir && mkdir dir` on the host followed within 60 s by a container
bind-mounting that path gives "Stale file handle" in that container until it is recreated. Host
notifications fix it (INVAL_ENTRY on the parent).

### Multiqueue (`feat/macos-virtiofs-multiqueue-1.19`, `KRUN_FS_QUEUES`)

7.0 maps vCPUs to request queues (`/sys/fs/virtiofs/*/mqs/`). One worker thread per queue, sharing the
server. Parallel load (`results/parallel.csv`, s):

| Test | 1 queue | 4 | 8 |
| --- | --- | --- | --- |
| 8 x 20k getattr | 1.15 | 2.59 | 3.46 |
| grep, xargs -P 8 | 9.97 | 10.91 | 14.50 |
| 80 API requests, 8 at a time | 2.41 | | 2.58 |

More queues are slower, probably because each worker spins 50 µs after its last request, so 8 workers keep host cores busy
that the 11 vCPUs need, and they contend on the server's inode and handle locks. Default stays 1.

### Guest polling (`guest/virtiofs-poll`, `poll_us`)

The module busy-waits after queueing a synchronous request (not READ/WRITE/FSYNC/FLUSH/SETLKW/
FALLOCATE/COPY_FILE_RANGE/DAX mappings, not background, not in atomic context) with the queue's
interrupt off, and ends completed requests itself. No change to fuse core; it builds against the HWE
headers with `make CC=gcc-13`. Latency, p50 µs (`results/lat-hwe70-guestpoll*.txt`):

| Op | Docker VMM | 7.0 poll_us=0 | 50 | 200 |
| --- | --- | --- | --- | --- |
| getattr | 5.8 | 16.5 | **3.6** | 3.6 |
| lookup_missing | 9.0 | 18.5 | 5.5 | 5.4 |
| statfs | 20.1 | 16.0 | 3.2 | 3.2 |
| open_close | 28.9 | 29.7 | **4.2** | 4.1 |
| open_read_close | 27.8 | 30.0 | 4.5 | 4.4 |

Workloads (same boot, no Lando; `lando start` broke during the round, see below):

| Test | Docker VMM | poll 0 | poll 50 | poll 200 | poll 50 + attr 60 s + notify |
| --- | --- | --- | --- | --- | --- |
| open_read_bind_20k | 0.813 | 0.704 | **0.172** | 0.170 | 0.173 |
| http_static_x50 | 4.7 | 5.76 | 4.21 | 4.16 | 4.73 |
| find_cold | 5.0 | 7.13 | 6.91 | 5.54 | 4.80 |
| find_warm | 5.5 | 5.79 | 2.72 | 2.52 | 0.92 |
| grep_warm | 2.2 | 4.60 | 4.77 | 5.06 | 4.46 |
| php_like_stat_10k | 0.93 | 0.61 | 0.41 | 0.43 | 0.37 |
| fe after 3 s pause | 0.045 | 0.087 | 0.060 | 0.061 | 0.053 |
| api after 3 s pause | 0.062 | 0.149 | 0.101 | 0.103 | 0.082 |

Idle CPU of krunkit unchanged (9.4% with poll 0, 9.6% with 50, app containers up): polling only runs
while a request is in flight. correctness.sh passes with poll 50 (`results/correctness-hwe70-guestpoll50.txt`).
grep_warm does not move with any change; not FUSE-bound, not explained.

### Host change notifications (prototype A of `docs/host-notifications.md`)

`feat/macos-virtiofs-host-notify-1.19` (on the multiqueue branch for the shared server): an FSEvents
stream on the shared directory (file events, `IgnoreSelf`, `NoDefer`, 20 ms latency) maps each path by
lstat dev/ino to the inode the guest knows and writes raw FUSE `INVAL_INODE` (the path, and the parent on
create/remove/rename) and `INVAL_ENTRY` (parent + name) to `KRUN_FS_NOTIFY_SOCKET`. Dropped events
(`MustScanSubDirs`, user/kernel dropped) invalidate every known inode. krunkit forwards guest vsock port
1030 to that socket (`notify-bin/krunkit`); `guest/notify-agent` (systemd unit) reads each message and writes
it to `/dev/virtiofs-notify`, which the guest module hands to the mount's FUSE connection.

With attr and entry 60 s: correctness.sh all fresh (in-place rewrite 1 ms, dir recreated 1 ms;
`results/correctness-hwe70-attr60-notify.txt`), in-place storm 0 stale after 1 s for 2000 and 20000 files,
checkout storm 0, modify visible in a container after 0.09 s (incl. `docker exec`).

Limits: rename gives FSEvents a path per side and both are invalidated, but a file renamed between two
directories the guest never looked up is skipped (nothing to invalidate). The FSEvents latency (20 ms) is
the floor. A write to `/dev/virtiofs-notify` racing with an unmount can use a freed `fuse_dev`. The
notifier and its thread live until krunkit exits; one guest connection at a time. Not in the Lando
workload yet (Lando broke, below).

### Not done / open

- Lando: during this round `~/projects/lando/core` moved to `feature/node24` with a commit that uses
  `fs.globSync`; the Lando binary then fails `lando start` with "fs.globSync is not a function". The
  lando-bench rows for the poll and notify runs are missing; containers were started with `docker start`.
- Rows labelled `brew-libkrun-hwe70-guestpoll50` ran on the Homebrew libkrun by mistake (a krunkit wrapper
  in `bin/` dropped `DYLD_LIBRARY_PATH`, which macOS strips for `/usr/bin/env`); kept as data: guest
  polling cut getattr there from 183 to 55 µs.
- find_cold and grep_warm on 7.0, the sync RELEASE: see above.

## Round 4 (2026-12-13, stopped early: the Mac ran on battery in low power mode)

The last suite run (`r4-q1` rows in micro.csv, knobs.csv, pause.csv, parallel.csv, `results/lat-r4-q1.txt`)
ran throttled (battery at 1 %, `lowpowermode 1`: getattr p50 6.8 µs against 3.6 µs in round 3) and is
not comparable. The profile A/B runs below were taken in the same conditions for both sides of each pair.

### Use-after-free in /dev/virtiofs-notify (fixed, `guest/virtiofs-poll` 1a1407a)

A write read the request queue's `fuse_dev` without a lock; an unmount frees it in
`virtio_fs_free_devs()` together with the last `fuse_conn` reference. With `slub_debug=FZPU` the old
module oopsed within seconds (`rwsem_read_trylock` <- `fuse_notify` <- `fuse_dev_do_write` <-
`virtio_fs_notify_write_iter`, `results/notify-stress-old-module.txt`). Fix: free_devs clears the pointer
under a spinlock first, the writer takes its own `fuse_conn` reference under that lock and writes through a
private `fuse_dev`. `tests/notify-unmount-stress.sh`, 600 s with slub_debug: 49815 unmount/mount cycles,
63 M delivered and 332 M rejected writes, no oops or poison (`results/notify-stress-fixed-module.txt`).
correctness.sh and the in-place storm pass with the fixed module.

### Where grep and cold find spend their time (`bench/profile-fs.sh`, lab build with KRUN_FS_PROFILE=1)

- bench-fs "grep_warm" is the first rg over the corpus after find: guest page cache cold for file data.
  Server time is dominated by OPEN (29k x ~106 µs, serialized in the one worker) because a host open on
  this Mac costs ~30 µs even from a single thread (`open`+`close` of the 29k PHP files: 0.9 s), READ is
  cheap when the host has the data cached. rg on the host itself spends 5.3 s of system time on the same
  files (0.8 s wall over 7 cores).
- The second rg reopened every file because the 4096-entry fd cache cycles: OPEN 71 µs, 2.4 s. With up to
  32768 cached fds: OPEN 8.8 µs, 1.4 s (`results/profile-fs-hwe70-attr60-notify*.txt`).
  Kept as `feat/macos-virtiofs-ro-fd-cache-1.19` bd74b799, which also raises the fd soft limit (launchd's
  256 was below the old fixed 4096).
- find_cold: 41769 READDIRPLUS for 16.6k directories on both 6.8 and 7.0, 59-129 µs each in the server,
  wall 4.4-9.4 s on either kernel (`results/profile-findcold-*.txt`). The round-3 "7.0 regression" is
  host-side variance, not the kernel. Keeping the snapshot for the end-of-listing READDIRPLUS made no
  measurable difference and was dropped.
- 7.0's synchronous RELEASE on virtio-fs is deliberate in Ubuntu's 7.0.0-44 (`fuse_file_put(ff,
  fc->auto_submounts)`, comment: shutdown waits do not work with submounts otherwise; mainline v7.0 has
  async). The server answers RELEASE in 1-2 µs and guest polling hides the round trip (open_close p50
  4.2 µs with poll_us=50), so nothing to do.

Not done in this round: the multiqueue A/B (d) and the long idle-CPU run (e, `bench/idle-cpu.sh` is ready),
and the Lando rows.

## Round 5 (2026-12-13, on AC power)

### Power history

`pmset -g log`: the Mac ran on battery from 2026-12-12 10:27 until it slept at 1 % on 2026-12-13 04:39, and the
battery power profile has `lowpowermode 1`. Every measurement before round 5 (results/ files from 2026-12-12 22:42
to 2026-12-13 04:34: rounds 1–4, the Docker VMM and vz rows included) therefore ran in low power mode. Ratios
measured back to back stay meaningful, absolute numbers do not. Round 4's last runs (near 1 %) were throttled further.
Round 5 measurements ran on AC from 09:00 to 11:34; the Mac went back to battery at 11:34:59, during the last idle
window (krun with host churn), whose host numbers are therefore missing (see below).
vz was deleted for disk space; its rows in earlier sections are old (battery) numbers.

### "degraded" start: /run/host-services (lima `fix/host-services-before-ssh-ready` cc3fa1d0)

The hostagent links the forwarded ssh-agent socket into `/run/host-services` right after the essential
requirements, i.e. as soon as `/run/lima-ssh-ready` holds the instance ID. `07-etc-environment.sh` writes that
marker, but since lima a5a00f36 (2026-06-26, "drop sudo for SSH host-services setup") the directory is created by
`26-host-services.sh`, after the scripts 08–25. On a fast host the link wins by a few hundred ms (one AC boot:
marker 09.880, directory 10.045, link 10.239); in low power mode, or whenever 08–25 take longer, `ln` fails with
"No such file or directory" and the instance is degraded. Fix: run the script as `06-host-services.sh`.

| Starts (`bench/start-loop.sh`, notify config) | degraded |
|---|---|
| before fix, AC power | 0 / 20 |
| before fix, AC, `sleep 1` added to 25-guestagent-base.sh | 10 / 10 |
| after fix, AC, same `sleep 1` | 0 / 10 |

The `sleep 1` was a temporary local edit to widen the window; the lab binaries are built from `lab/all-fixes`
(9828c40a) without it. Upstream issue #5971 reports the same error for macOS guests (no boot scripts there), a
different case.

### Comparison (`bench/round5.sh`, `bench/summarize.py`, results/round5-summary.csv)

Medians of 3 runs (q4/q8: 2), spread in brackets. All krun rows use lab/round4 (e994909f); "p50" = guest
`virtiofs.poll_us=50`, attr 1 s / entry 60 s unless "notify" (attr/entry 60 s plus host notifications).
Docker VMM: same scripts against desktop-linux (`bench/vmm-run.sh`; no parallel tests).

| Test | Docker VMM | 6.8 | 7.0 p0 | 7.0 p50 | 7.0 p50 notify | + 4 queues |
|---|---|---|---|---|---|---|
| open_read_bind_20k (s) | 0.57 (0.53–0.61) | 0.278 | 0.502 | 0.118 | 0.120 | 0.120 |
| scandir_bind_2k | 0.010 | 0.011 | 0.011 | 0.011 | 0.011 | 0.011 |
| stat_bind_200k (cached) | 0.134 | 0.206 | 0.207 | 0.206 | 0.207 | 0.209 |
| http_static_x50 | 3.11 (3.07–3.33) | 3.47 | 3.69 | 3.27 | 3.30 | 3.34 |
| find_cold | 3.89 (3.83–8.22) | 3.68 | 3.99 | 3.25 | 3.51 | 3.56 |
| find_warm | 4.11 (4.10–5.64) | 4.13 | 4.32 | 1.77 | 0.67 | 0.68 |
| grep_warm | 1.78 | 3.82 (1.38–3.92) | 3.96 | 3.43 (2.64–3.74) | 2.73 (1.06–2.80) | 1.54 |
| php_like_stat_10k | 0.73 | 0.43 | 0.43 | 0.31 | 0.25 | 0.255 |
| FE after 3 s pause | 0.043 | 0.055 | 0.064 | 0.048 | 0.041 | 0.041 |
| API after 3 s pause | 0.054 | 0.097 | 0.112 | 0.079 | 0.058 | 0.059 |
| getattr p50 (µs) | 4.1 | 12.5 | 11.9 | 2.5 | 2.5 | 2.55 |
| open_close p50 (µs) | 24.2 | 11.3 | 21.5 | 2.9 | 2.9 | 3.2 |
| lookup_missing p50 (µs) | 5.2 | 13.6 | 13.3 | 3.8 | 3.8 | 3.9 |

Spreads not shown are in results/round5-summary.csv (min, max per test).

### Multiqueue (poll 50 + notify)

| Parallel load (s) | 1 queue | 4 queues | 8 queues |
|---|---|---|---|
| 8 × 20k getattr | 1.20 (1.13–1.27) | 0.725 | 0.69 |
| grep, xargs -P 8 | 7.98 (7.39–8.04) | 5.32 | 5.08 |
| grep, one process | 8.73 | 8.76 | 8.76 |
| 80 API requests, 8 at a time | 1.75 (1.44–1.97) | 1.47 (1.29–1.64) | 1.45 |
| 80 API requests, serial | 4.11 | 4.07 | 4.08 |

On AC, multiqueue helps parallel load by 20–40 % and costs serial requests at most 0.3 µs per op; round 3's
slowdown was a low-power artefact. Keep it, with 4 queues (8 adds nothing).

### Idle CPU (`bench/idle2.sh`, results/idle-r5.csv, 20 min windows, bench containers running)

| % of one core | Docker VMM idle | Docker VMM host churn | krun idle | krun host churn |
|---|---|---|---|---|
| host | 13.1 (com.docker.sailor 12.3) | 9.3 (sailor 8.8) | pending | pending (battery) |
| guest | 5.9 | 4.1 | 3.2 | 1.9 |

The krun host rows are missing: `idle2.sh` (and `idle-cpu.sh`) matched the lima driver instead of krunkit
(fixed now), and the Mac was on battery by the end. krunkit's cumulative CPU over its whole 41.6 min run (boot,
idle window, churn window) was 313 s, 12.5 % of a core on average: 11 vCPU threads 17–20 s each (halt polling),
the FSEvents dispatch thread 105 s (almost all during the churn window: 15.4 M file operations in a shared
directory), vsock muxer 5 s, fs workers ~0. The churn writer is extreme (≈13k ops/s); FSEvents processing is
the one cost that grows with host activity. Docker VMM's host CPU did not rise during churn (9.3 vs 13.1 %); why, is not known. Pending: a clean krun host measurement on AC, then decide on
`FSEventStreamSetExclusionPaths` (e.g. `~/Library`) or watching only bind-mounted paths.

### Branches

lima `fix/host-services-before-ssh-ready` cc3fa1d0, lima `lab/all-fixes` 9828c40a (built into lima/_output),
libkrun `lab/round5` = `lab/round4` e994909f (no libkrun change this round; staged in lib/).

## Round 6 (2026-12-13, on battery, low power mode off)

All runs on battery (98 % down to 57 %), `lowpowermode 0` checked before each block; the battery state is noted
in the CSVs. libkrun `lab/round6` (bf839035, staged in lib/), guest 7.0.0-44 with the virtiofs-poll module from
DKMS, full config: guest `poll_us=50`, notify, attr/entry 60 s, `KRUN_FS_QUEUES=4`, halt polling 50 µs unless
noted.

### Idle CPU (20 min windows, bench containers running; results/idle-r6.csv, results/fsevents-r6.csv)

Host CPU of krunkit per thread from `tools/threadcpu.py` (proc_pidinfo), Docker VMM per process.

| % of one core | Docker VMM | krun, halt polling 50 µs | krun, no halt polling |
|---|---|---|---|
| host, idle | 12.3 (sailor 11.5) | 10.5 (vCPU threads 10.5, notifier 0.01) | 6.4 (vCPU threads 6.0, vsock muxer 0.4) |
| guest, idle | 5.6 | 3.5 | 3.7 |
| host, synthetic churn (≈13k file ops/s) | 8.8 * | 17.7 (vCPU 8.2, FSEvents/notifier 9.5) | – |
| guest, synthetic churn | 3.9 * | 3.3 | – |

Idle rows are the r6b/r6c runs with fseventsd quiet; the first run (r6) gave the same picture (VMM 11.4, krun
10.3 / 6.7). \* The Docker VMM churn window ran while fseventsd was still working off an hour-long backlog from
the krun churn window (see below), so it is not a clean comparison.

### FSEvents: restricting the watcher is not needed (bench/fsevents-round6.sh)

Realistic host activity, fseventsd quiet before each scenario (`tools/fsevcount` counts events under `$HOME`
with the notifier's flags; `tools/probe.py` rewrites a file in place every 2 s and times until a container that
cached it for 60 s sees the new content):

| Scenario | events/s (avg / peak) | from ~/Library | notifier CPU (% core) | probe median / max |
|---|---|---|---|---|
| normal use, 10 min | 1.4 / 87 | 57 % | 0.02 | 18 / 87 ms |
| IDE-like cache writes (20k files in ~/Library/Caches) | 225 / 15,987 | 99.8 % | 0.19 | 17 / 85 ms |
| install-like (copy + delete 22k vendor files) | 302 / 17,363 | 0 % | 0.14 | 17 / 53 ms |
| `git checkout` of 2,072 files and back | 211 / 15,011 | 0 % | 0.12 | 17 / 59 ms |

(The vCPU threads ran at 85–97 % during these windows because of the probe's own 200 `cat`/s loop in the
container; that is the probe, not the notifier.) The notifier stays far below 1 % of a core and notifications are
not delayed by bursts, so neither `FSEventStreamSetExclusionPaths` for `~/Library` (at most 0.2 % in an IDE burst)
nor watching only bind mounts (the krun profile shares the whole home anyway, `mounts: []`) is worth building.

What did go wrong is the synthetic churn of round 5's `idle2.sh` (≈13k ops/s for 20 min, 34 M events in two
windows): fseventsd (≈230 % CPU) fell behind for more than an hour and dropped events about every two seconds.
Each drop made the notifier send one `INVAL_INODE` per known inode, a few hundred thousand messages, and the
guest's vCPUs spent ~80 % of a core applying them. Fixed: dropped events, and an agent (re)connecting, now send a
single `FUSE_NOTIFY_INC_EPOCH` (Linux 6.16+; the module allows it): the guest looks up every cached name again,
which refreshes attributes too. The notifier's own cost scales with the event rate, about 0.8 % of a core per
1,000 events/s.

### Long timeouts only while the guest is notified (libkrun 4f7364bc, 1bc49dcf)

With notifications configured, libkrun caps attr/entry timeouts at 1 s until the guest agent connects, and again
once it disconnects (the agent never writes, so a read returning on the socket means it is gone). The agent
connects only after it opened `/dev/virtiofs-notify`, so a guest with the stock virtiofs module (e.g. after a
kernel update the DKMS build could not handle) gets the short timeouts. results/fallback-r6.csv:

| Host in-place edit, visible in a container after | agent running | agent stopped | agent restarted |
|---|---|---|---|
| file looked up after the agent state changed | 0.074 s | 1.022 s | 0.081 s |
| file cached (60 s) before the agent stopped | – | 47.8 / 58.8 s (rest of its timeout) | fresh 1 s after restart (INC_EPOCH on connect) |

A guest cache entry made while the agent was connected keeps its 60 s after the agent stops; only a reconnect
(systemd restarts the agent after 1 s) or the timeout clears it. A deliberate `systemctl stop` therefore leaves up
to 60 s of staleness; a reboot (kernel update) starts with empty caches.

### Guest module through DKMS (guest/virtiofs-poll 298d3cd, 577b34a)

`dkms install virtiofs-poll/1` builds the module for every kernel apt installs. `prepare-source.sh` fetches that
kernel's `fs/fuse` sources from Ubuntu's kernel git (`Ubuntu-<version>` tag of the resolute tree) and applies
`patches/virtiofs-poll.patch`; checked: fetch + patch for 7.0.0-44.44 reproduces the committed sources exactly, a
6.8 kernel fails the build. On a kernel update apt runs DKMS: if fetch or patch fails, the stock module loads after
the reboot, the share works without polling and without notifications, and libkrun keeps 1 s timeouts. The kernel
is not pinned (`apt-mark hold` deliberately not used).

### Halt polling is opt-in (libkrun e568260e on feat/hvf-halt-poll-1.19)

`KRUN_HALT_POLL_US=<n>` enables it (and with it the userspace GICv3); unset or 0 keeps the in-kernel HVF GIC as
upstream. `bench/restart-krun.sh lab` sets 50 unless the variable is given. Trade-off in the full config
(guest polling on), results/lat-r6-halt50.txt / lat-r6-halt0.txt:

| p50 / p90 (µs) | halt poll 50 | off |
|---|---|---|
| getattr | 2.5 / 3.1 | 3.6 / 9.0 |
| lookup_missing | 3.5 / 4.7 | 8.3 / 10.9 |
| statfs | 2.1 / 2.7 | 3.1 / 7.5 |
| open_close | 2.6 / 2.8 | 3.0 / 3.3 |
| idle host CPU | 10.5 % | 6.4 % |

With guest polling the gain is smaller than in round 2 (46 → 18 µs then): mostly the p90 tail. It costs about
4 % of a core while idle. Adaptive halt polling (KVM-style grow/shrink per vCPU) was not built.

### Branches

libkrun: `feat/hvf-halt-poll-1.19` e568260e (amended: opt-in), `feat/macos-virtiofs-host-notify-1.19` 4f7364bc +
1bc49dcf, `lab/round6` bf839035 (= lab/round4 + halt-poll opt-in + both notify commits). Guest module 298d3cd
(DKMS), 577b34a (INC_EPOCH). New: `bench/idle-round6.sh`, `bench/fsevents-round6.sh`, `tools/threadcpu.py`,
`tools/fsevcount.c`, `tools/probe.py`; `idle2.sh` no longer fails when a guest process exits during the snapshot.

## Weak Mac simulation (2026-12-13, on battery, low power mode off)

Question: on a weaker Mac (think M1, 4 GiB for the VM), do the krun optimisations (halt polling, guest polling)
cost so much idle CPU, energy or host performance that they are unacceptable for daily use, and how does Docker
VMM compare? Measurement only; no change to libkrun, the guest module, Colima or Lima.

### Method

- Both VMs at 4 vCPU / 4 GiB: Docker Desktop through `Cpus`/`MemoryMiB` in settings-store.json (the original file
  has neither key: 11 CPUs / 7.75 GiB by default; restored byte for byte afterwards), the krun profile through
  `cpu`/`memory` in `~/.colima/krun/colima.yaml` (restored from a copy, 11 / 8 GiB).
- Weak CPU: every process of the VM stack (`com.docker.*` incl. `com.docker.sailor`; krunkit, limactl hostagent,
  lima-driver-krunkit, ssh mux) gets `taskpolicy -b -p` (darwin background). Checked with per-core load
  (`bench/weakmac-cores.py`): during the micro tests 157–173 % on cpu0–5 (the six E-cores), 2–20 % on the P-cores.
- Three configurations: Docker VMM; krun full (halt poll 50 µs, guest `poll_us=50`, notify, attr/entry 60 s, 4
  queues); krun without polling (`KRUN_HALT_POLL_US=0`, `poll_us=0` written to sysfs after boot; the parameter is
  0644 and read on every request). Docker Desktop was stopped during the krun blocks.
- File benchmarks as in round 5, three runs each (`bench/weakmac-bench.sh`), plus one unpinned run per
  configuration at 4/4 (full-speed M3 cores, only the resources reduced).
- Idle: 12 min windows with the bench containers running (`bench/weakmac-idle.sh`: `idle2.sh`, per thread with
  `tools/threadcpu.py`, `top -stats power`).
- Contention (`bench/weakmac-contention.sh`): host job = 6 processes × 60 M Python loop iterations under
  `taskpolicy -c background` (same E-cores, same priority as the VM), median of 3; guest job = loop of
  open_read_bind_20k in the php container. Then one benchmark pass under continuous host load.
- Attribution (`bench/weakmac-attrib.sh`): open_read_bind_20k and `lat` (5000) per halt/guest poll combination,
  without and with host load.
- Energy: `sudo powermetrics` needs a password, so not measured; top's energy impact equals the CPU % for these
  processes (no GPU, no notable wakeup weighting), so it is CPU time again. No host memory pressure was simulated.

### Limits

Darwin background is harsher than an M1: a single-threaded Python loop takes 4.25 s on a background E-core against
1.08 s on a P-core (3.9×); guest `php_cpu_loop` 0.37–0.40 s against 0.058–0.071 s in round 5 (5–6×). An M1 P-core
is roughly 1.3–1.4× slower than an M3 Pro P-core, so the pinned setup is about three times weaker per thread than
an M1 P-core, closer to an M1 E-core. Darwin background also throttles disk I/O when there is competing I/O and
may coarsen timers. The pinned numbers are therefore a worst case, the unpinned run the best case; a real M1 lies
in between. Unpinned rows are single runs.

### File benchmarks, pinned to E-cores (s, medians of 3; results/micro.csv, knobs.csv, pause.csv, lat-wm-*.txt)

| Test | Docker VMM | krun full | krun without polling |
|---|---|---|---|
| open_read_bind_20k | 5.33 | 1.01 | 8.04 |
| find_cold | 33.1 | 34.0 | 32.8 |
| find_warm | 33.6 | 6.61 (2.85–6.73) | 7.78 |
| grep_warm | 16.2 | 8.03 | 8.31 |
| php_like_stat_10k | 3.47 (2.51–3.99) | 1.37 | 1.35 |
| FE after 3 s pause | 0.243 | 0.251 | 0.250 |
| API after 3 s pause | 0.332 | 0.381 | 0.360 |
| http_static_x50 | 18.3 (16.7–20.8) | 28.0 | 26.6 |
| getattr p50 / p90 (µs) | 35.2 / 54.5 | 21.0 / 61.8 | 198 / 233 |
| open_close p50 / p90 (µs) | 233 / 282 | 21.5 / 22.7 | 361 / 392 |

Unpinned, 4 vCPU / 4 GiB (one run each):

| Test | Docker VMM | krun full | krun without polling |
|---|---|---|---|
| open_read_bind_20k | 0.49 | 0.112 | 1.04 |
| find_cold | 3.09 | 7.40 | 4.27 |
| find_warm | 3.26 | 0.64 | 1.16 |
| grep_warm | 2.33 | 1.38 | 1.37 |
| php_like_stat_10k | 0.67 | 0.23 | 0.23 |
| FE / API after pause | 0.040 / 0.053 | 0.033 / 0.050 | 0.037 / 0.051 |
| http_static_x50 | 2.66 | 3.20 | 3.75 |
| getattr p50 (µs) | 3.8 | 2.5 | 21.5 |

### Idle (12 min, bench containers running; results/weakmac/idle.csv)

| % of one core | Docker VMM | krun full | krun without polling |
|---|---|---|---|
| host | 18.3 (sailor 16.0, four threads at 3.9 each; backend 1.9) | 13.0 (4 vCPU threads 3.2 each) | 8.0 (vCPU threads 2.0 each) |
| guest | 13.3 | 8.3 | 7.2 |

The lima/colima helpers add about 0.15 % (1.4 s CPU in 16 min). Polling costs 5 % of an E-core while idle,
krun without polling half of Docker VMM.

### Contention (results/weakmac/contention.csv, attrib.csv)

Host job wall time (s), no VM running: 18.24.

| | Docker VMM | krun full | krun without polling |
|---|---|---|---|
| host job, VM idle | 18.66 (+2 %) | 18.70 (+3 %) | 18.62 (+2 %) |
| host job, guest job running | 21.93 (+20 %) | 18.84 (+3 %) | 20.42 (+12 %) |
| guest loops/min alone | 8 | 98 | 7 |
| guest loops during the 3 host jobs (~60 s) | 7 | 6 | 4 |
| guest loops/min under host load | 6 | 0 | 3 |

One benchmark pass under continuous host load (s):

| Test | Docker VMM | krun full | krun without polling |
|---|---|---|---|
| open_read_bind_20k | 9.33 | 145 | 51.1 |
| find_cold | 39.0 | 475 | 76.7 |
| find_warm | 40.5 | 2396 | 318 |
| grep_warm | 42.4 | 307 | 62.4 |
| php_like_stat_10k | 5.60 | 447 | 14.3 |
| FE / API after pause | 0.67 / 2.69 | 2.54 / 1.34 | 0.50 / 0.51 |
| http_static_x50 | 144 | 285 | 43.7 |
| getattr p50 / p90 (µs) | 40 / 64 | 10,314 / 11,786 | 1,297 / 1,886 |

Which polling does it (open_read_bind_20k s; getattr p50 µs), krun pinned:

| halt poll / guest poll | alone | under host load |
|---|---|---|
| 50 / 50 (full) | 0.96; 20.8 | 117; 10,288 |
| 0 / 50 | 0.85; 20.5 | 46.5; 1,254 |
| 50 / 0 | 8.03; 196 | > 300 (timeout) |
| 0 / 0 | 8.18; 198 | 51.1; 1,346 |

Docker VMM keeps its per-request latency under host load (getattr 35 → 40 µs) and takes its share from the host
job instead (+20 %). krun's request path collapses when the E-cores are oversubscribed: 6–7× without polling,
over 100× with halt polling. Halt polling is the culprit: a vCPU that spins after WFI occupies a core that the
virtio-fs worker (another host thread) needs to answer the very request the guest waits for; guest polling alone
is neutral under load (46.5 vs 51.1 s) and keeps its 9× gain unloaded. Halt polling brought nothing measurable
unloaded either (0.96 vs 0.85 s, getattr 20.8 vs 20.5 µs). Why Docker VMM degrades so little is not known; one
explanation would be request handling on the vCPU thread itself, without a cross-thread wakeup. Its HTTP path
suffers more than krun's without polling (http_static 144 vs 44 s, API 2.69 vs 0.51 s).

### Memory (after the benchmark; results/weakmac/memory.csv)

| | Docker VMM | krun |
|---|---|---|
| VM process RSS | sailor 1.9–2.0 GB | krunkit 2.6 GB |
| VM process footprint (Activity Monitor) | sailor 88–152 MB (guest RAM not attributed) | krunkit 0.91–0.92 GB |
| other processes, RSS | backend ×3 0.44 GB, Docker Desktop UI 0.39 GB, build 45 MB | limactl 50–66 MB, driver 35 MB |
| system anonymous memory vs no VM | +3.9 GiB | +1.4–1.6 GiB |

The last row compares vm_stat snapshots taken at different times with other apps running; read it as a rough
indication that Docker VMM keeps most of its 4 GiB resident while krun has less of its guest memory resident.

### Conclusions

- Idle and energy: acceptable for both krun variants; krun full uses 13 % of an E-core, 5 points more than without
  polling and 5 points less than Docker VMM.
- Under host CPU load on a weak machine, halt polling makes the share unusable (requests in the 10 ms range,
  `find` over the corpus 40 min). Halt polling should stay opt-in, and the lab default (`restart-krun.sh`
  sets 50) is wrong for weak Macs; adaptive halt polling would have to back off as soon as the vCPU thread
  does not get the core.
- Guest polling (`poll_us=50`) can stay on by default: no idle cost, 8–9× faster small requests, neutral under load.
- Even without polling, krun degrades much more under host CPU contention than Docker VMM (open_read 6×
  against 1.75×); that is the one area where Docker VMM is ahead, together with HTTP inside the VM.

### Scripts and restore

New: `bench/weakmac-lib.sh` (power gate, pinning), `weakmac-docker-res.sh`, `weakmac-bench.sh`, `weakmac-idle.sh`,
`weakmac-contention.sh`, `weakmac-hostload.py`, `weakmac-cores.py`, `weakmac-attrib.sh`, `weakmac-all.sh`,
`weakmac-restore.sh`. Backups and logs in results/weakmac/ (backup/, power.log, restore.log, restore2.log).
After the runs: krun stopped at 11 CPU / 8 GiB (colima.yaml and lima.yaml identical to the backup), Docker
Desktop running with settings-store.json identical to the backup (`docker info`: 11 CPUs, 8319299584 bytes),
context desktop-linux, `docker run --rm alpine:3` works. Battery 57 % → 31 % over the whole session.

## Round 7 (2026-12-13, on battery, low power mode off; stopped early at 15 %)

Measurement only. krun in the recommended config: guest `poll_us=50`, notify agent, attr/entry 60 s,
4 queues, halt polling off. `restart-krun.sh` turns an unset `KRUN_HALT_POLL_US` into 50, so the round 7 scripts
pass `KRUN_HALT_POLL_US=0` (libkrun treats 0 like unset; checked in the krunkit process environment). Shared
helpers in `bench/round7-lib.sh` (power gate, `krun_rec`). Docker Desktop at its normal 11 CPUs / 8 GiB,
settings untouched, stopped during the krun blocks. Battery 31 % → 16 % during the krun blocks (results/round7/
power.log); at 16 % the run paused and was then continued on request with light, unloaded work only (floor 8 %).
Results and logs in results/round7/.

### Files held open while the host changes them (bench/round7-hold.sh, tools/holdprobe.c)

A container process opens and mmaps eight 8 KiB files, then logs every change of fstat size/mtime, `pread` at
offset 0 and the first bytes of mapped pages 0 and 1. The host rewrites them in place, rewrites them larger,
truncates them to 100 bytes and replaces them by rename. "B" files are opened by a second container 5 s after the
change, "A" files only at the end (separate directories: a readdirplus refreshes every entry in the directory,
which in a first try made the A files fresh as a side effect).

| Holder sees the change after | Docker VMM | krun, notify | krun, INC_EPOCH only (agent stopped during the change, restarted 3 s later) | Homebrew libkrun 1.19.8 (attr/entry 5 s) |
|---|---|---|---|---|
| in place, grow, truncate: fstat, read, mmap | ≤ 20 ms | 30–40 ms | at the holder's 60 s attribute expiry (55.7 s after the change), or at once when any process looks the name up | ≤ 5 s (0.1 s in the run) |
| rename replace: fd of the old file | old content, works for 100 s | old content until the 60 s attribute expiry, then fstat and read fail with ESTALE; mmap keeps the old pages | same | fstat and read fail with ENOENT at the first GETATTR (≤ 5 s) |
| a fresh process | new content | new content | new content | new content |

Truncation gives SIGBUS on the second mapped page everywhere, as on Linux. With notifications krun behaves like
Docker VMM for files that keep their inode. INC_EPOCH only invalidates dentries: an inode that nobody looks up by
name keeps its 60 s attributes and page cache (KEEP_CACHE; AUTO_INVAL_DATA only acts when attributes are
refetched), so after lost events a long-running reader can be stale for up to 60 s, where the stock 5 s timeouts
bounded that at 5 s. The ESTALE on a held fd after a rename replace is not new (stock libkrun fails sooner): the
macOS passthrough answers GETATTR by inode, and the replaced file is gone on the host. Answering GETATTR with
`FUSE_GETATTR_FH` from the open handle's fd would keep such readers working as on Docker VMM.

### Unattended upgrades in the krun guest (bench/round7-upgrades.sh, read-only; results/round7/upgrades.txt)

`unattended-upgrades` is not installed (Colima's image ships without it), `/etc/apt/apt.conf.d` has no
`20auto-upgrades`/`10periodic`, `APT::Periodic` is unset, so `apt-daily.timer` and `apt-daily-upgrade.timer`
(enabled) do nothing. Lima's `upgradePackages` is off and cloud-init has no package_upgrade. Docker packages are on
hold (Colima). Installed kernel metas: `linux-generic-hwe-24.04` (7.0.0-44) and `linux-image-virtual` (6.8.0-117).
`GRUB_DEFAULT=0` boots the highest version; in this lab `/etc/default/grub.d/99-lab-kernel.cfg` (from
`guest-kernel.sh`) pins 7.0.0-44. So the guest kernel changes only through a user's `apt upgrade` (which pulls new
HWE and virtual kernels; DKMS builds the module then) and takes effect at the next VM start.

### Kernel command line (bench/round7-cmdline.sh, round7-cmdline-all.sh; results/round7/cmdline.*)

Parameters set through `GRUB_CMDLINE_LINUX` in `/etc/default/grub` (the cloud image's 50-cloudimg-settings.cfg
overrides `GRUB_CMDLINE_LINUX_DEFAULT`), update-grub, VM restart, `/proc/cmdline` checked each time. Original file
restored afterwards, `/proc/cmdline` identical to results/round7/cmdline-orig.txt. Medians of 3 (s), lat p50 (µs):

| | stat_bind_200k | stat_overlay_200k | php_like_stat_10k | getmypid × 2M | stat_cached in container | getattr in guest |
|---|---|---|---|---|---|---|
| baseline | 0.189 | 0.174 | 0.25 | 0.255 | 0.5 | 2.3 |
| mitigations=off | 0.190 | 0.178 | 0.25 | 0.262 | 0.5 | 2.3 |
| apparmor=0 | 0.144 | 0.146 | 0.23 | 0.284 | 0.3 | 2.6 |
| audit=0 | 0.188 | 0.176 | 0.26 | 0.257 | 0.5 | 2.5 |
| all three | 0.135 | 0.140 | 0.26 | 0.261 | 0.3 | 2.5 |
| all three + init_on_alloc=0 randomize_kstack_offset=off | 0.124 | 0.128 | 0.22 | 0.244 | 0.3 | 2.3 |
| Docker VMM (round 5) | 0.134 | 0.14 | 0.73 | – | – | 4.1 |

The cached-stat gap is AppArmor: with it enabled Docker confines every container with `docker-default`, and each
path lookup goes through its path-based hooks; Docker VMM's LinuxKit kernel has no AppArmor (LSMs
capability,bpf,landlock). stat on the overlay root is as slow as on the bind mount, so it is not virtio-fs.
`mitigations=off` changes nothing on this guest (spectre_v2 "CSV2, but not BHB" and spec_store_bypass
"Vulnerable" are reported the same with and without, and identically in Docker VMM's guest, whose cmdline has no
mitigation switches). audit=0 changes nothing (no auditd, no rules). Ubuntu's hardening defaults
(init_on_alloc, per-syscall kernel stack randomisation) cost another ~8 %. Docker VMM's cmdline also carries
`virtiofs.poll_us=200`: Docker polls in its guest virtio-fs driver too.

### Named volume vs bind mount (bench/round7-vol.sh; results/round7/vol.csv)

Same tests in fresh containers for both; volume `r7corpus` = copy of corpus/cms plus the api files. krun medians
of 3, Docker VMM single runs (s):

| Test | bind Docker VMM | bind krun | volume krun | volume Docker VMM |
|---|---|---|---|---|
| find_cold | 5.77 | 2.96 | 1.56 | 1.31 |
| find_warm | 4.71 | 0.64 | 0.60 | 0.51 |
| grep_warm | 1.55 | 0.87 | 0.43 | 0.58 |
| php_like_stat_10k | 0.67 | 0.23 | 0.23 | 0.30 |
| stat_200k | 0.142 | 0.154 | 0.161 | 0.123 |
| open_read_20k | 0.588 | 0.096 | 0.053 | 0.041 |
| scandir_2k | 0.006 | 0.005 | 0.007 | 0.007 |

For reads the krun bind mount is within 2× of ext4 on virtio-blk (warm metadata equal), Docker VMM's bind mount 3–14×.

### Write-heavy workloads (bench/round7-write.sh; results/round7/write.csv)

tar extract of the corpus vendor tree (macOS tar added AppleDouble entries: 48.8k files, 211 MB), Symfony-like
cache warmup (10k PHP files via tempnam + rename) and a second warmup over them, npm-like extraction (33k
synthetic files, gzip), `rm -rf` of everything. krun medians of 3, Docker VMM single runs (s):

| Test | bind Docker VMM | bind krun | volume krun | volume Docker VMM |
|---|---|---|---|---|
| tar extract, 48.8k files | 9.98 | 12.95 | 1.33 | 1.71 |
| cache warmup, 10k | 2.73 | 3.22 | 0.56 | 0.80 |
| cache rewarm, 10k | 3.23 | 3.88 | 0.58 | 0.59 |
| npm extract, 33k | 6.38 | 7.74 | 0.69 | 0.99 |
| rm -rf all | 8.70 | 13.28 | 0.76 | 0.77 |

On bind mounts writes cost 7–17× a volume on both; krun is 18–53 % slower than Docker VMM here, the one file
benchmark family where it is behind. The host saw every file right after each step (counts 48,817 / 58,817 /
92,157 / 0), and 100 host edits made right after the extraction were visible to a new container at once (0 stale)
on both, so notifications keep up with the guest's own write flood.

### Thread placement and QoS (bench/round7-load.sh, round7-qos.sh, tools/threadperf.py; results/round7/threads*.csv, qos.csv)

Neither libkrun nor krunkit sets a QoS class anywhere (no `pthread_set_qos_class_self_np`, the FSEvents dispatch
queue is created without attributes): vCPU (`fc_vcpu N`), `fs worker` (one per queue), block, net and vsock
threads inherit the default. `tools/threadperf.py` reads per-thread run time and cycles per core type
(`PROC_PIDTHREADCOUNTS`, xnu private) and the scheduling priority:

| Thread group, % on P-cores (priority) | krun, light benchmark | krun, 11 busy host processes | Docker VMM sailor, light benchmark |
|---|---|---|---|
| vCPU threads | 68–91 % (31) | 29–32 % (31) | 76 % (31) |
| virtio-fs request handling | `fs worker` × 4: 100 % (31) | 55–73 % (31) | no fs worker thread: requests are served on the vCPU threads (67 % CPU during the benchmark) |

Unloaded QoS experiment (libkrun `lab/round7-qos` 8f13a0b3, `KRUN_LAB_QOS_VCPU`/`_FS`; staged only for these runs):

| vCPU + fs worker QoS | open_read_bind_20k (s, 3 runs) | getattr p50/p90 (µs) | open_close p50/p90 |
|---|---|---|---|
| not set | 0.109 / 0.105 / 0.106 | 2.3 / 2.5 | 2.6 / 2.8 |
| user-interactive | 0.109 / 0.103 / 0.105 | 2.3 / 2.3 | 2.6 / 2.6 |
| user-initiated | 0.109 / 0.104 / 0.104 | 2.3 / 2.5 | 2.5 / 2.6 |

The call returns 0, but proc_pidinfo still reports priority 31 for those threads (also in a trivial test program
started from a terminal), so whether the class takes effect for a process launched this way is unclear. Under 11
unpinned busy Python processes (default QoS, one run) krun degraded only mildly: open_read 0.107 → 0.123 s,
getattr p50/p90 2.5/2.6 → 2.6/5.9 µs, lookup_missing 3.7/4.0 → 8.3/8.8 µs. The structural difference to Docker
VMM is visible: sailor handles virtio-fs on the vCPU thread that made the request, krun hands every request to a
worker thread that must be woken and scheduled, which costs most when cores are oversubscribed (weak-Mac run).

### Not measured (deferred, run on AC)

- Item 6 under load: Docker VMM with the same host load (`round7-load.sh vmm r7-load-vmm`), krun with 22 busy
  processes, and the QoS variants under load (`round7-qos.sh` with a load running; needs lab/round7-qos staged
  again, then `cp results/round7/backup/libkrun.1.dylib lib/`).
- Item 7 (`round7-db.sh <ctx> <label>`; code read: krunkit passes no `sync=`, so `krun_add_disk2` uses
  `SyncMode::Relaxed` on macOS: VIRTIO_BLK_F_FLUSH is offered and a guest flush becomes `fsync()`, not
  F_FULLFSYNC), item 8 (`round7-http.sh`; the krun VM sits on Lima's user-v2 network, port forwarding by ssh),
  item 9 (`round7-cpu.sh host|<ctx>`), item 10 (`round7-weak.sh`, Docker VMM at its normal 11/8 because its
  settings must not change; Colima's defaults without flags are 2 CPUs, 2 GiB, 100 GiB disk).
- Docker VMM rows of items 4 and 5 are single runs.

### Scripts and state

New: `bench/round7-lib.sh`, `round7-hold.sh`, `round7-upgrades.sh`, `round7-kinfo.sh`, `round7-cmdline.sh`,
`round7-cmdline-all.sh`, `round7-vol.sh`, `round7-write.sh`, `round7-load.sh`, `round7-qos.sh`, `round7-db.sh`,
`round7-http.sh`, `round7-cpu.sh`, `round7-weak.sh`; `tools/holdprobe.c`, `threadperf.py`, `cpubench.c`,
`r7micro.php`, `r7dyn.php`; test data (synthetic) in inotify-test/r7data. Named volume `r7corpus` left in both
engines for the deferred runs. After the round: krun stopped at 11 CPUs / 8 GiB (colima.yaml and lima.yaml
identical to results/round7/backup), guest `/proc/cmdline` identical to the original, lib/ byte-identical to the
round-6 staged build, libkrun checked out on lab/round6, Docker Desktop running (11 CPUs, 8319299584 bytes),
context desktop-linux, `docker run --rm alpine:3` works.

## Round 8 (2026-12-14, on AC power, low power mode off)

Goal: good write performance on bind mounts, also on E-cores, with as few host-load runs as possible (exactly one,
item 3d). krun in the recommended config throughout: guest `poll_us=50`, notify agent, attr/entry 60 s, 4 queues,
halt polling off. `restart-krun.sh` now defaults `KRUN_HALT_POLL_US` to 0 (it was 50), so no script has to pass it.
The guest kernel command line carries `apparmor=0` permanently (`GRUB_CMDLINE_LINUX` in /etc/default/grub, the
original kept as /etc/default/grub.r8orig and results/round8/grub.orig; `/proc/cmdline` = round 7 original +
`apparmor=0`). Helpers in `bench/round8-lib.sh`; power log in results/round8/power.log (100 %, AC, every block).
Docker Desktop at 11 CPUs / 8 GiB, settings untouched, stopped during the krun blocks.

### Method

E-cores are simulated by confining the running VM processes with `taskpolicy -b -p` ("bg", the weak-Mac method;
it also throttles disk I/O). A relaunch through `taskpolicy -b -g default` (efficiency cores without the I/O
throttle, `KRUN_LAB_ECORE=1` in notify-bin/krunkit) was tried once and was slower (tar 412 s vs 328 s), so the work
is CPU-bound and bg is used for all E-core rows, for Docker VMM as well. Write benchmark = `round7-write.sh bind`
through `bench/round8-write.sh` (results/round8/write.csv, medians with `bench/round8-median.py`). After each change:
correctness.sh, notify visibility with tools/probe.py (results/round8/probe.csv; `bench/visibility.sh` was not run
because it deletes everything under inotify-test/, including the r7data test set) and the round 7 hold test.

### Changes

| Item | Where | Commit | Kept |
|---|---|---|---|
| 1a INC_EPOCH plus INVAL_INODE for every open inode (on dropped events and on agent connect) | libkrun `fix/macos-virtiofs-notify-open-files-1.19` | 9063c81b | yes |
| 1b GETATTR of an open file through its fd, fallback to any open handle when the path is gone | libkrun `fix/macos-virtiofs-getattr-fh-1.19` | 26066874 | yes |
| 2b submounts only when asked for (module param `submounts`, default N; Ubuntu 7.0 makes RELEASE synchronous when `auto_submounts` is set) | guest/virtiofs-poll | a4ebc2e | yes |
| 2b poll FLUSH and WRITE replies up to `poll_write_max` (64 KiB) | guest/virtiofs-poll | 87d42d6 | yes |
| 2d setattr times with one `utimensat()` instead of open + futimens + close | libkrun `feat/macos-virtiofs-utimensat-1.19` | e11faacb | yes |
| 2d answer missing xattrs (security.capability on every write) from listxattr | libkrun `feat/macos-virtiofs-xattr-miss-1.19` | 6c7a9dff | yes |
| 2d unlink/rename: keep an unlinked inode only while the guest holds it open; `unlinkat` without a dir fd | libkrun `feat/macos-virtiofs-cheaper-unlink-1.19` | 0a685a92 | yes |
| 2c echo suppression | not built: FSEvents IgnoreSelf already drops the guest's own writes (0–7 notifier messages per write benchmark) | – | – |
| 2e FUSE writeback cache | existing knob `KRUN_FS_WRITEBACK=1` | – | no (slower and breaks host visibility, below) |
| integration | libkrun `lab/round8` = lab/round6 + 69f18efe, ed612436, f6560abd, a0740064, b8e3e6aa; staged in lib/ | b8e3e6aa | |
| profile build | libkrun `lab/round8-profile` (+ per-opcode server time, notifier counters; not staged) | 83ec5b74 | |

`cargo test -p krun-devices --lib` on lab/round8: 95 passed. New tests: `dropped_events_also_invalidate_open_files_only`,
`open_file_replaced_on_the_host_keeps_its_attributes`, `setattr_sets_times_without_following_symlinks`,
`lacks_xattr_tells_present_from_missing_names`, `unlink_keeps_only_files_the_guest_holds_open`,
`rename_over_an_open_file_keeps_it_usable`. The guest module (DKMS, /usr/src/virtiofs-poll-1) is the 87d42d6 state;
patches/virtiofs-poll.patch regenerated.

### Results: files held open (results/round8/hold/)

| Holder sees the change after | round 7 krun | round 8 krun |
|---|---|---|
| in place, grow, truncate (notify) | 30–40 ms | 40–60 ms |
| same, agent stopped during the change (INC_EPOCH only) | at the 60 s attribute expiry | when the agent reconnects |
| rename replace: fd of the old file | ESTALE after 60 s | old content for 100 s, no ESTALE (as Docker VMM) |

Truncation still gives SIGBUS on the second mapped page, as on Linux. correctness.sh with the final build: all OK
(results/round8/correctness-d.txt); probe.py: median 17 ms, max 48 ms, 0 missed.

### Results: write path (s, medians of 3; bg rows of b2 are single runs)

| Step | tar 48.8k | cache warmup | rewarm | npm 33k | rm -rf |
|---|---|---|---|---|---|
| task 1 build, submounts on | 13.79 | 3.39 | 3.77 | 7.89 | 13.75 |
| + submounts off (async RELEASE) | 12.46 | 3.05 | 3.78 | 7.23 | 13.48 |
| + poll FLUSH/WRITE | 10.86 | 2.65 | 3.14 | 6.05 | 13.32 |
| + utimensat, xattr miss, cheaper unlink (lab/round8) | **8.89** | **2.30** | **2.79** | **5.39** | 9.57 |
| lab/round8 + writeback cache | 9.71 | 2.75 | 3.21 | 5.92 | 10.87 |
| Docker VMM | 10.07 | 2.77 | 3.10 | 6.40 | **9.27** |
| E-cores (bg): task 1 build | 327.7 | 74.0 | 72.6 | 262.1 | 116.5 |
| E-cores: + submounts off | 310.1 | 65.9 | 60.6 | 242.3 | 106.8 |
| E-cores: + poll FLUSH/WRITE | 283.8 | 56.8 | 57.4 | 250.4 | 121.8 |
| E-cores: lab/round8 | 247.2 | 53.5 | 55.0 | 225.3 | 85.3 |
| E-cores: Docker VMM | **184.6** | **50.3** | **49.3** | **167.6** | **67.4** |

Unpinned, krun now beats Docker VMM on every write test but rm -rf (+3 %); round 7 had krun 18–53 % behind.
On E-cores krun is 7–34 % slower (tar +34 %, npm +34 %, rm +27 %). Host visibility after the steps: 0 stale host
edits in every run, except with the writeback cache: 99 of 100 host edits made after the extraction were stale in
the guest, and every test got slower, so writeback stays off. Close latency of a small write in the guest
(tools/closelat.c): 25 µs with submounts, 19 µs without, 1.9 µs with FLUSH polling.

Host syscall costs behind the changes (tools/hostwlat.c, results/round8/hostwlat.txt, µs): create 45, open+close
via /.vol 12, chmod 13, utimensat 10.7 vs open+futimens+close 23.5, getxattr of a missing name 9–15 vs listxattr
3.3, dir open + openat to keep an unlinked inode 20.7, unlinkat 33, rename 45, fstatat 0.9.

Profiles (`bench/round8-profile-write.sh`, lab/round8-profile; results/round8/profile-write-*.txt): tar server time
9.06 s → 7.08 s of 8.49 s wall. Per request: SETATTR 19.3 → 12.8 µs, GETXATTR 13.5 → 5.1, UNLINK 76.6 → 49.2,
RENAME 70–106 → 51–96, FORGET 5.7 → 1.1; CREATE stays ~50 µs (the host create itself is 45). Unpinned, only ~3 µs per
request is guest and transport overhead, and worker polling catches almost every request (66 wakes for 69k
messages).

### Results: database and HTTP (results/round8/db.csv, http.csv; single runs)

| | Docker VMM | krun |
|---|---|---|
| fio volume: IOPS / fsync p50 / p99 (µs) | 35556 / 20.6 / 152.6 | 11767 / 58.1 / 391.2 |
| fio bind mount: IOPS / fsync p50 / p99 (µs) | 7010 / 108 / 420 | 24171 / 28 / 45 |
| MariaDB import extended / single, flush=1 (s) | 0.75 / 1.03 | 0.68 / 1.81 |
| MariaDB import extended / single, flush=2 (s) | 0.70 / 0.47 | 0.65 / 0.52 |
| HTTP host → container, static keep-alive / close / 16 parallel | 0.48 / 0.69 ms / 14781 req/s | 0.31 / 0.42 ms / 15456 req/s |
| HTTP host → container, PHP keep-alive / close / 16 parallel | 0.80 / 0.81 ms / 1094 req/s | 0.53 / 0.60 ms / 1510 req/s |
| container → container, static keep-alive / close / 16 parallel | 0.070 / 0.160 ms / 36363 req/s | 0.059 / 0.079 ms / 49999 req/s |
| container → container, PHP keep-alive / close / 16 parallel | 0.25 / 0.26 ms / 9523 req/s | 0.15 / 0.15 ms / 10526 req/s |

HTTP latencies are p50. krun's host path is Lima's port forward; the guest address (192.168.5.1 on user-v2) is not
reachable from the host, so there is no "direct VM IP" row. The volume (virtio-blk) is slower on krun: krunkit
passes no `sync=`, a guest flush becomes `fsync()` on the disk image, and single-row inserts with
innodb_flush_log_at_trx_commit=1 show it (1.81 s vs 1.03 s). `round7-http.sh` now feeds the parallel URLs as a curl
config on stdin (4000 arguments exceeded the container's argument limit) and times with python or /proc/uptime
(busybox date has no %N).

### Results: the one host-load run (bench/round8-load.sh; results/round8/load.csv, threads.csv)

11 unpinned busy processes, all cores at 100 %. Docker VMM first, then krun (lab/round8) with Docker Desktop stopped.
No busy process left afterwards.

| | Docker VMM idle | Docker VMM load | krun idle | krun load |
|---|---|---|---|---|
| open_read_bind_20k (s, 3 runs) | 0.524 / 0.507 / 0.525 | 0.739 / 0.704 / 0.751 | 0.088 / 0.087 / 0.117 | 0.121 / 0.111 / 0.117 |
| getattr p50/p90 (µs) | 3.5 / 4.0 | 4.1 / 10.4 | 2.6 / 2.8 | 4.0 / 5.8 |
| lookup missing p50/p90 | 4.9 / 5.5 | 5.6 / 13.7 | 3.8 / 4.0 | 4.0 / 8.7 |
| open+close p50/p90 | 18.9 / 19.3 | 18.4 / 39.9 | 2.5 / 2.6 | 5.1 / 5.3 |
| vCPU threads, share of time on P-cores (threadperf) | 78 % | 43 % | 74 % | 22 % |

threadperf rows were moved from results/round7/threads.csv to results/round8/threads.csv. Both lose
~35–40 % throughput under load; krun stays 6× faster on reads, and its p90 grows less.

### Results: smaller VM (bench/round8-weak.sh; results/round8/weak.csv)

find_cold, fresh VM and dropped caches per run, unpinned: 4 vCPUs / 4 GiB 3.61, 3.36, 2.79 s (median 3.36);
11 vCPUs / 8 GiB 2.80, 2.81, 2.80 s. Afterwards krun colima.yaml, lima colima.yaml and lima.yaml byte-identical to
results/round8/backup (11 CPUs, 8 GiB).

### Limits

- Item 3c (CPU virtualisation overhead, `round7-cpu.sh`) skipped by decision.
- The remaining gap is on E-cores only. The E-core profile (results/round8/profile-write-d-bg.txt) shows why:
  tar 244 s wall, 104 s in the server (CREATE 555 µs, RELEASE 236, SETATTR 166, WRITE 160, GETXATTR 106: host
  syscalls ~10× slower on bg E-cores), 507k worker wakeups (≈ one per request, polling does not help there),
  notify-to-wake mean 56 µs (npm 117 µs), max up to 1.36 s. Docker VMM serves virtio-fs on the vCPU thread that
  made the request and saves those wakeups (~12 %+ of E-core wall time). Serving requests on the vCPU thread is
  the next lever; the syscall time itself would stay.
- E-core rows use bg (also throttles I/O); the single `ecore` relaunch was slower, so I/O throttling is not the
  cause, but only one run backs that.
- Docker VMM E-core rows also via bg. The b2 E-core row is a single run. DB and HTTP are single runs.
- Incident: while cleaning up test containers, `docker rm -f` on all krun containers also removed the Lando
  containers of the benchmark app, the Lando proxy and other projects' containers in the krun engine. The benchmark
  app was recreated from its compose file under ~/.lando/compose/ without lando (apache aliases and php user
  mapping re-applied; API 200, FE 500 "page is not configured" as before). The lando proxy (traefik) and the other
  projects' containers were not recreated: a `lando start` in those projects rebuilds them.

### Scripts and state

New: `bench/round8-lib.sh`, `round8-write.sh`, `round8-profile-write.sh`, `round8-median.py`, `round8-load.sh`,
`round8-weak.sh`; `tools/hostwlat.c`, `closelat.c`. Changed: `restart-krun.sh` (halt polling default 0),
`round7-http.sh` (parallel run), notify-bin/krunkit (`KRUN_LAB_ECORE`; original in results/round8/backup). After
the round: krun stopped at 11 CPUs / 8 GiB, guest cmdline = original + `apparmor=0`, lib/ = lab/round8 b8e3e6aa
(byte-identical to results/round8/backup/libkrun-r8-d.dylib), libkrun checked out on lab/round8, Docker Desktop
running (11 CPUs, 8319299584 bytes), context desktop-linux, `docker run --rm alpine:3` works.

## Round 9 (2026-12-14, on AC power, low power mode off)

Goal: good performance on efficiency cores. Round 8's E-core profile showed about one worker wakeup per virtio-fs
request; Docker VMM serves requests on the vCPU thread that kicked the queue. Round 9 builds that into libkrun
(macOS/HVF path) and measures it. krun in the recommended config as in round 8 (guest `poll_us=50`, notify agent,
attr/entry 60 s, 4 queues, halt polling off, `apparmor=0`). E-core rows use `taskpolicy -b` on the running VM
processes ("bg"), as all round 8 E-core rows did, so they compare with round 8's Docker VMM E-core rows. Medians of 3
(results/round9/read.csv, write.csv; `bench/round8-median.py`). Docker Desktop was stopped during the benchmark runs;
the last steps (idle window, correctness checks) ran while the user worked with Docker Desktop, and Docker VMM was not
measured again.

### Design (libkrun `feat/virtiofs-vcpu-inline-1.19`)

- A guest QueueNotify is an MMIO write that the HVF vCPU loop hands to the MMIO bus, which until now locked the
  device's transport and wrote the queue's eventfd; the worker thread (epoll plus 50 µs polling) then served the queue.
  The bus now has a lock-free fast path per register (`Bus::insert_fast_write`); the HVF device manager installs one on
  the notify register of devices that offer a `queue_notify_handler`. Holding the transport mutex during a request
  would have serialised all queues and the guest's interrupt acknowledgement behind it.
- Queues are shared between the worker and the vCPU threads (`SharedQueue`: mutex, eventfd, time of last service);
  the request context (memory, interrupt, server) moved into one struct both use. On a notification for a request
  queue the vCPU thread takes the queue with `try_lock`, serves up to `KRUN_FS_INLINE_MAX` (16) requests with the usual
  disable/enable-notification loop and signals the used ring itself. If the lock is held (worker or another vCPU), the
  budget runs out, or the next request should not hold a vCPU, it writes the eventfd as before and the worker takes
  over, so no notification is lost. The high priority queue always stays with its worker.
- Two rules came from the measurements. (1) Serve inline only if the queue has been idle for at least
  `KRUN_FS_INLINE_IDLE_US` (10 µs): serving on the vCPU adds the service time to the guest's MMIO exit, which a polling
  worker overlaps with it, so always-inline made unpinned writes 8–17 % slower; a request that follows closely goes to
  the worker, which then polls for the rest of the burst. (2) Hand READ, RELEASE, RELEASEDIR, FSYNC(DIR), lock,
  fallocate, copy-range, mapping, forget and interrupt requests to the worker: the guest sends asynchronous requests
  (RELEASE, readahead) while holding `fc->bg_lock`, and serving them inline kept that spinlock held while the other
  vCPUs spun on it; a parallel ripgrep on E-cores went from 4.9 s to 40.8 s before this rule.
- Guest module (guest/virtiofs-poll a9968e8): a request that will be polled turns the queue interrupt off before the
  kick, not after it; with inline serving the reply is in the used ring before the poll starts, and every polled request
  had raised an interrupt and a done_work run (250k interrupts in one lat run).
- Knob: `KRUN_FS_INLINE=0` off, `1` adaptive (default), `2` every notification inline (still with rule 2);
  `KRUN_FS_INLINE_IDLE_US`, `KRUN_FS_INLINE_MAX`. The lab knob log line shows `inline=<env>/<max>`.

### Results, unpinned (P-cores)

| | off | inline 1 (default) | inline 2 (before rule 2) | Docker VMM (round 7/8) |
|---|---|---|---|---|
| getattr p50 / p90 (µs) | 2.5 / 2.6 | 2.5 / 2.6 | 3.9 / 4.1 | 3.5 / 4.0 |
| lookup_missing p50 / p90 | 3.8 / 4.2 | 3.8 / 3.8 | 5.3 / 5.5 | 4.9 / 5.5 |
| open_close p50 / p90 | 2.3 / 2.6 | 2.5 / 2.8 | 6.9 / 8.0 | 18.9 / 19.3 |
| open_read_bind_20k (s) | 0.092 | 0.092 | 0.196 | 0.524 |
| find_warm | 0.44 | 0.43 | 0.48 | 4.71 |
| php_like_stat_10k | 0.21 | 0.22 | 0.21 | 0.67 |
| grep_warm | 0.87 | 0.89 | 1.04 | 1.55 |
| tar 48.8k | 8.66 | 8.65 | 10.04 | 10.07 |
| cache warmup | 2.27 | 2.27 | 2.60 | 2.77 |
| cache rewarm | 2.77 | 2.73 | 3.06 | 3.10 |
| npm 33k | 5.36 | 5.24 | 6.09 | 6.40 |
| rm -rf | 9.55 | 9.37 | 9.39 | 9.27 |

### Results, E-cores (bg)

| | off | inline 1 (default) | inline 2 (before rule 2) | Docker VMM (round 8) |
|---|---|---|---|---|
| getattr p50 / p90 (µs) | 5.9 / 6.2 | 6.0 / 6.6 | 12.1 / 31.8 | – |
| lookup_missing p50 / p90 | 8.9 / 10.4 | 9.0 / 27.2 | 15.9 / 32.9 | – |
| open_close p50 / p90 | 4.8 / 5.7 | 4.9 / 5.8 | 17.1 / 29.2 | – |
| open_read_bind_20k (s) | 0.309 | 0.241 | 0.637 | – |
| find_cold | 24.1 | 14.5 | 13.7 | – |
| find_warm | 2.27 | 2.05 | 2.07 | – |
| grep_warm | 4.90 | 4.21 | 32.3 | – |
| php_like_stat_10k | 0.96 | 0.99 | 0.85 | – |
| tar 48.8k | 269.7 | **196.3** | 191.4 | 184.6 |
| cache warmup | 58.3 | **47.4** | 43.3 | 50.3 |
| cache rewarm | 57.2 | **45.3** | 42.7 | 49.3 |
| npm 33k | 235.8 | **175.8** | 182.8 | 167.6 |
| rm -rf | 85.1 | **65.0** | 54.7 | 67.4 |

Docker VMM read rows on E-cores at 11 vCPUs were never measured (the weak-Mac rows are at 4 vCPUs) and could not be
added this round. The adaptive mode before rule 2 (r9-ad rows in the CSVs) had the same write gains but grep_warm 40.8 s.
E-core write runs vary a lot between sessions (the off tar runs of this round: 250–272 s, round 8's lab/round8 row:
247 s); off and inline were measured back to back. With inline on, krun is now close to Docker VMM on E-core writes
(faster on both cache warmups and rm, 5–6 % slower on tar and npm) and stays faster on P-cores. One cost: the
lookup_missing p90 on E-cores rose from 10 to 27 µs (p50 unchanged).

Worker wakeups (lab/round9-profile, `KRUN_FS_PROFILE=1`, one run each; results/round9/profile-write-p-*.txt):

| | tar | warmup | rewarm | npm | rm |
|---|---|---|---|---|---|
| E-cores off: worker wakes | 526k | 123k | 127k | 349k | 282k |
| E-cores inline: worker wakes / served inline | 89k / 488k | 22k / 108k | 31k / 106k | 61k / 331k | 133k / 189k |
| unpinned off: worker wakes | 3.7k | 35 | 10k | 140 | 44k |
| unpinned inline: worker wakes / served inline | 4.7k / 1.0k | 21 / 40 | 10k / 41 | 224 / 141 | 40k / 346 |

On E-cores inline serving removes 70–85 % of the wakeups (rm keeps the FORGETs of the high priority queue); the rest
are the asynchronous requests of rule 2 and requests within 10 µs of the previous one. Unpinned, the polling worker
catches almost everything and inline serving is rarely taken, which is why P-core numbers do not change.

### Idle CPU (bench/round9-idle.sh, 10 min, bench containers running, inline on; results/round9/idle.csv)

Host 7.96 % of one core (vCPU threads 7.88, fs workers 0.00), guest 4.68 %. Round 6's krun without halt polling had
6.66 / 3.67 (20 min, on battery, Docker Desktop stopped). The fs worker and inline paths do not run at idle; the
difference follows the guest's own activity (containerd, dockerd, guest agent higher than in round 6) and this window
ran with Docker Desktop in use by the user. An inline-off window in the same conditions was not run, so "idle not
worse" rests on the per-thread split, not on an A/B.

### Correctness (inline on)

correctness.sh identical to round 8 (results/round9/correctness.txt); probe.py 30 samples, median 17 ms, max 58 ms,
0 missed; hold test (results/round9/hold/) as round 8: holders see in-place/grow/truncate changes 32 ms after the host
change, SIGBUS on the truncated second page. Parallel stress (`bench/round9-stress.sh`: 8 grep containers, 4
writer containers with write/rename/read-back/delete, 2 lat loops), unpinned and bg: 0 failed jobs, 0 bad read-backs,
8000/8000 files on the host with correct content, grep hits equal to the host's, no virtio/fuse/hung/stall messages in
the guest kernel log. `cargo test -p krun-devices --lib` on lab/round9: 101 passed (new: inline serving, busy and
inactive queues, budget hand-off, adaptive idle rule, asynchronous requests, bus fast path).

### Limits and risks

- A request served inline blocks the kicking vCPU for its host syscall; the guest cannot take interrupts or IPIs on
  that vCPU meanwhile. Bounded by the budget and rule 2, but a single slow host call (network file system below the
  share, a stuck FSEvents-heavy directory) now stalls a vCPU instead of a worker. No host-load test was run.
- Rule 2 is an opcode list; a synchronous request sent under a guest spinlock that is not on it would still be served
  inline. The guest module knows exactly which requests it polls; passing that as a hint would be more precise.
- With the stock guest module (no `poll_us`), inline serving still works but each reply raises an interrupt; not
  measured.
- E-core rows are bg (also I/O throttled), single machine, medians of 3 with large session-to-session variance.

### Branches and state

libkrun `feat/virtiofs-vcpu-inline-1.19` (on `feat/macos-virtiofs-multiqueue-1.19` 5575c970): 9416b924, 7c03dfb0,
40966b43, 6b582df4, 99be7548, ea7eb89c. Integration `lab/round9` = lab/round8 + those (49f51d70, a8a1d834, 6677b070,
44349d9c, 2a1a45b5, ed9b5370) + 3756fab1 (knob log), head ed9b5370, staged in lib/ (sha256 c2384c12…, copy in
results/round9/backup/libkrun-r9.dylib). `lab/round9-profile` = lab/round9 + profile commit (not staged). Guest module
guest/virtiofs-poll a9968e8, installed through DKMS in the krun guest. New scripts: `bench/round9-lib.sh`,
`round9-read.sh`, `round9-write.sh`, `round9-matrix.sh`, `round9-profile.sh`, `round9-profile-write.sh`,
`round9-idle.sh`, `round9-stress.sh`. Overwriting the signed lib/ dylib in place makes the next krunkit start die with
SIGKILL ("failed to check krunkit version: signal: killed"); remove the file first and re-sign, as stage-lib.sh's
codesign does. Engine inventory at the start and end in results/round9/engine-*.txt. After the round: krun stopped at
11 CPUs / 8 GiB (colima.yaml, lima.yaml unchanged), guest cmdline = original + `apparmor=0` (checked before the stop),
Docker Desktop running (11 CPUs, 8319299584 bytes), context desktop-linux, `docker run --rm alpine:3` works.

## Round 10 (2026-12-14, on AC power, low power mode off)

Final checks of the recommended stack before the sleep test: the Lando workload, things not measured so far, and one
more host-load run on the efficiency cores. krun in the recommended config of round 9 (lib/ = lab/round9 ed9b5370,
guest module a9968e8, notify agent, attr/entry 60 s, 4 queues, inline serving on, halt polling off, `apparmor=0`).
The user worked with Docker Desktop and Lando on their own projects throughout (a Teams call during part C); Docker
VMM was only touched with a few `docker --context desktop-linux run --rm` containers. Scripts `bench/round10-*`,
results in results/round10/.

### Lando against the krun engine without switching the docker context

The installed Lando (3.26.10 with the user's core fix) follows `DOCKER_HOST`: `DOCKER_HOST=unix://…/krun/docker.sock
lando config --path engineConfig` reports the krun socket, and the fix passes `DOCKER_HOST` on to docker compose.
`bench/lando-on.sh` now sets `DOCKER_HOST` per call and only falls back to the global context switch (logged with
times) when Lando does not report the socket, as a released Lando would. The global context stayed `desktop-linux`
the whole round.

One trap: Lando keeps the proxy ports in the shared `~/.lando/cache/proxyCache`, and the proxy compose files in
`~/.lando/proxy/`. A `lando start` on krun while the Docker Desktop proxy holds 80/443 picks fallback ports and
caches them; the next `lando start` on Docker Desktop then sees cached ports that differ from 80/443, scans, finds
80 taken by its own proxy and moves that proxy to a fallback port. `lando-on.sh` therefore gives the bench runs their
own cache key and fixed ports (`LANDO_PROXY_CACHE=proxyCacheBench`, `LANDO_PROXY_HTTP_PORT='"18080"'`,
`LANDO_PROXY_HTTPS_PORT='"18443"'`; the quotes keep the ports strings, as Lando compares them with `===`) and
restores `~/.lando/proxy/proxy-*.yml` afterwards (backup in results/round10/backup/lando-proxy). proxyCache and the
proxy files were byte-identical before and after. Anyone who runs Lando on both engines needs the same care, or
`lando poweroff` before switching (install/README).

### Results: Lando (s; krun medians of 3, min–max in brackets; bench/round10-lando.sh, results/round10/lando-*.csv)

`lando start` rebuilt the missing proxy in the krun engine (on 18080/18443). The FE request answers 500 ("page is
not configured") as in rounds 1–9; it is timed all the same.

| Test | krun round 10 | Docker VMM (2026-12-12 23:20) | krun lab/final attr 60 s (same session as Docker VMM) |
|---|---|---|---|
| lando_start | 4.91 (4.75–6.20) | 6.26 | 5.28 |
| typo3_cache_flush | 3.11 (2.73–3.83) | 4.45 | 4.59 |
| fe_first_after_flush | 0.260 | 0.49 | 0.87 |
| fe_warm (median 10) | 0.048 | 0.058 | 0.058 |
| be (median 10) | 0.605 | 0.90 | 0.92 |
| symfony_cache_clear | 5.10 (4.93–10.0) | 7.74 | 8.18 |
| api_first_after_clear | 0.238 | 0.44 | 0.79 |
| api_warm (median 20) | 0.047 | 0.067 | 0.069 |
| composer dump-autoload | 2.81 (2.70–4.42) | 5.28 | 5.17 |
| typo3_list | 0.94 | 0.78 | 0.98 |
| fe after 3 s pause (median 6) | 0.042 | 0.045 | 0.046 |
| api after 3 s pause (median 6) | 0.059 | 0.062 | 0.069 |

The Docker VMM row is the only Lando run on Docker VMM: a single run on 2026-12-12, on battery in low power mode
(see round 5 "Power history"), so the absolute comparison favours krun; the krun row of that same session shows how
much of the gap is power state. krun is now ahead on every step but `typo3 list` (+0.16 s). Not re-measured on
Docker VMM because the user worked there.

### Checks (bench/round10-*.sh)

| Check | Result | Status |
|---|---|---|
| inotify in containers | none of the host changes reach a watcher (below) | problem, not fixed |
| stock virtiofs module | works, correct, slower than Docker VMM (below) | ok; agent fixed |
| amd64 images | binfmt with QEMU 7.0 user mode is registered (Colima); `alpine` amd64 runs, a shell loop is 5.6× slower than arm64 | ok |
| wodby/adminer:4.7 amd64 | its entrypoint (Go 1.6 binary) dies with `failed to create new OS thread (errno=22)`, on krun **and** on Docker VMM; with `--entrypoint php` it runs (PHP loop 0.32 s krun, 0.61 s Docker VMM) | same as Docker VMM |
| host.docker.internal | 192.168.5.2, reaches host servers on 127.0.0.1 and on all interfaces (the first request right after boot timed out once, then 6/6) | ok |
| DNS, ssh agent | public names resolve; `/run/host-services/ssh-auth.sock` exists and `ssh-add -l` answers (exit 0), as on Docker VMM | ok |
| disk space | deleting data frees nothing until `fstrim`: 2 GiB written and deleted in a volume, datadisk 10.5 → 12.5 GiB, after `fstrim` 10.5 GiB again (virtio-blk discard works; Ubuntu's `fstrim.timer` runs weekly; no online `discard`) | ok, documented |
| ownership, modes | as Docker VMM: files created as root or any uid belong to the Mac user on the host; in containers every user sees all files as their own and may write and chmod them; `chown` is accepted and has no effect (`tools/fs-owner.py`; up to krun-lab-1.1.3 the owner was whoever asked first, so Git reported "dubious ownership" and `chmod`, `utime` and `chown` by other users failed with EPERM); `chmod +x` and host chmod round-trip; symlinks both ways and hard links work | ok |
| case-insensitive names | as Docker VMM: `case.txt` and `CASE.txt` are one file; `mv Dir dir` fails with EINVAL, `mv a.txt A.txt` keeps the old name | same as Docker VMM |
| paths outside $HOME | `-v /tmp/x:/m`, `/private/tmp`, `$TMPDIR` give an empty directory created in the VM, without an error; Docker VMM shares them | problem, documented |
| guest clock | systemd-timesyncd active and synchronised (ntp.ubuntu.com, offset 0.8 ms, poll 32 s – 34 min); guest 12.7 ms ahead of the host (median of 5 samples with 0.4 ms RTT) | ok; sleep test pending |

#### inotify (bench/round10-inotify.py; results/round10/inotify-*.txt)

Watchers: `inotifywait -m -r` (alpine) and recursive `fs.watch` in node (node:22-alpine on krun, node:20 on Docker
VMM), both on a fresh bind-mounted directory; the host edits in place, creates, deletes, saves atomically (temp file
renamed over the target, as PhpStorm's safe write and vim do), renames, and creates a file in a new subdirectory.
Seen = the watcher printed a line naming the file within 3 s (5 s with mountInotify), 5 repetitions, latency in ms
on the host clock.

| Host change | krun | krun + Colima mountInotify | Docker VMM |
|---|---|---|---|
| edit in place | 0/5 | 5/5, 184 ms (ATTRIB + CLOSE_WRITE) | 5/5, 16 ms |
| create | 0/5 | 5/5, 155 ms (ATTRIB + CLOSE_WRITE, no CREATE) | 5/5, 14 ms |
| delete | 0/5 | 0/5 | 5/5, 13 ms (node 0/5) |
| atomic save | 0/5 | 0/5 | 5/5, 14 ms |
| rename | 0/5 | 0/5 | 5/5, 14 ms |
| new dir + file | 0/5 | 0/5 | node 5/5, inotifywait 0/5 |

Changes made inside the VM (another container) do reach the watcher. Colima's mountInotify (lab Colima, enabled
for the test in colima.yaml and restored) watches the bind mounts of running containers with FSEvents (every 5 s it
asks docker for the mounts), takes only "modified" events, and for each runs two ssh commands in the guest (`stat`,
then `chmod <same mode>` and an empty append, which also changes the host file's ctime); at most 50 paths per
500 ms. It cannot express deletes or renames, and an atomic save arrives as a rename, so PhpStorm with safe write
would not trigger a watcher. Not enabled in the install bundle.

The fix that matches Docker VMM belongs in the guest module: the notify stream already carries per-file
INVAL_INODE (modified) and INVAL_ENTRY (parent + name) messages. After forwarding one to FUSE, the module could look up
the inode or the name (cached dentry before, lookup after) and call fsnotify itself: FS_MODIFY for a regular file's
INVAL_INODE, FS_CREATE when a name appears, FS_DELETE when it goes, FS_MODIFY/MOVED_TO when it was replaced. No host
round trip, no write back to the host. About 100 lines of kernel code with dentry references and locking in the
notify write path; not built this round. Until then users have to run watchers on the Mac (host npm, as the
benchmark app does already) or let them poll (`CHOKIDAR_USEPOLLING=1`, webpack `watchOptions.poll`); install/README says so.

#### Stock module fallback (bench/round10-modcheck.sh; results/round10/modcheck-*.txt)

The stock module was made the default with a depmod override (`override virtiofs * kernel/fs/fuse` in
/etc/depmod.d, `depmod -a`, VM restart); removing the file and `depmod -a` restored ours. virtiofs is not in the
initramfs, so nothing else was needed. The stock module ignores `poll_us=50` from /etc/modprobe.d with a kernel
message and loads.

| | our module (before / after) | stock module |
|---|---|---|
| correctness.sh | all OK | all OK; host in-place rewrite seen after 479 ms, dir recreate 670 ms (ours 1 ms) |
| probe.py, 30 in-place host edits | median 16 / 17 ms, max 59 / 63 ms | median 182 ms, max 263 ms, 0 missed |
| getattr p50 / p90 (µs) | 2.6 / 2.8 | 27.1 / 32.9 (inline off: 24.0 / 30.7) |
| lookup_missing p50 / p90 | 4.0 / 4.2 | 28.8 / 34.0 |
| open_close p50 / p90 | 2.5 / 2.9 | 42.7 / 49.4 |
| virtiofs interrupts during lat | 41.6k (27k/s) | 182k (37k/s) |
| open_read_bind_20k (s) | 0.092 (round 9) | 1.006 |
| find_warm / grep_warm / php_like_stat_10k | 0.43 / 0.89 / 0.22 (round 9) | 7.62 / 1.71 / 0.54 |
| kernel log | clean | clean but for "unknown parameter 'poll_us' ignored" |

Without the module krun works and stays correct, but small requests are about ten times slower than with it and
slower than Docker VMM (round 8: getattr 3.5 µs, open_read_bind_20k 0.52 s, find_warm 4.7 s), since every reply
waits for an interrupt and halt polling is off. Inline serving makes no difference there. Host edits show within
the 1 s attribute cap libkrun applies without an agent.

Found on the way: the notify agent opened `/dev/virtiofs-notify` with Python's `open(..., "wb")`, which creates a
regular file in /dev when the device does not exist (stock module) and then failed every second with ENOTTY. Fixed in
guest/notify-agent 97334de (branch `fix/open-without-create`, fast-forwarded into main): `os.open(O_WRONLY)` without
O_CREAT. Installed in the lab guest; the bundle now pins it.

### Results: host load on the efficiency cores (bench/round10-ecore-load.sh; results/round10/ecore-load.csv)

krun relaunched with `KRUN_LAB_ECORE=1` (krunkit under `taskpolicy -b -g default`: efficiency cores, default disk
I/O), 11 vCPUs / 8 GiB. Host load: six busy Python loops under `taskpolicy -c background` (the weak-Mac load, as
separate processes so that killing them leaves nothing behind). One run each.

| | E-cores, alone | E-cores, host load | same, bg-pinned like round 9, alone | round 9 bg, alone | weak-Mac Docker VMM, load | weak-Mac krun full / no polling, load |
|---|---|---|---|---|---|---|
| getattr p50 / p90 (µs) | 123 / 426 | 8,669 / 15,505 | 21.5 / 41.6 | 6.0 / 6.6 | 40 / 64 | 10,314 / 11,786; 1,297 / 1,886 |
| lookup_missing p50 / p90 | 231 / 460 | 8,701 / 16,016 | 54.0 / 65.2 | 9.0 / 27.2 | – | – |
| open_close p50 / p90 | 312 / 812 | 12,023 / 21,587 | 17.2 / 20.1 | 4.9 / 5.8 | – | – |
| open_read_bind_20k (s) | 18.7 | 316 | 0.618 | 0.241 | 9.33 | 145 / 51.1 |
| find_warm (s) | 56.2 | not run | – | 2.05 | 40.5 | 2396 / 318 |
| round 8 write set | – | not run | – | tar 196, npm 176 | – | – |

Docker VMM was not run (the user worked with it). The weak-Mac rows come from a different session (2026-12-13, on
battery, 4 vCPU / 4 GiB, bg-pinned, Docker Desktop alone on the Mac).

Under load every file request takes 9–14 ms (p50): getattr 70× this session's unloaded E-core value (open_read 17×)
and 200× Docker VMM's weak-Mac value under the same kind of load. Even `stat` of a cached file (`stat_cached`) took
8 ms; a guest stack sample showed the path walk revalidating the directory through FUSE (`fuse_permission` →
`fuse_do_getattr`). krunkit got 16–21 % of one core in total (vCPU threads 17 %, fs workers
4 %) while the six loops took 60–76 % each: krun's threads at background priority hardly get scheduled on saturated
efficiency cores, and each request needs them several times. Inline serving (round 9) does not change this at 11
vCPUs, and halt polling was off. At that rate the warm-up pass of find_warm (230k files) and the write set (tar alone
~200k requests) would have taken hours, so they were not run; the lat run alone took 24 min. The load processes
were stopped after each phase and none was left (`ps`).

Two caveats. The unloaded E-core rows of this session are already 3–5× worse than round 9's (bg-pinned: getattr 21.5
vs 6.0 µs, open_read 0.62 vs 0.24 s) because the Mac was busy (a Teams call, mediaanalysisd on the efficiency cores).
And launching krunkit in the background (`KRUN_LAB_ECORE=1`) was 30× slower than pinning the running VM
(open_read 18.7 vs 0.62 s alone, back to back); round 8 saw the same direction (tar 412 vs 328 s). Why is not known.
The weak-Mac Docker VMM rows were bg-pinned, so the fair comparison would be a bg-pinned krun under load, which was
not run (one load run only). Conclusion unchanged from the weak-Mac round: on a Mac whose efficiency cores are
saturated by background work, krun's share degrades by two orders of magnitude while Docker VMM keeps its latency;
on P-cores (round 8 load run) krun stays ahead.

### State after the round

Changed: `bench/lando-on.sh` (DOCKER_HOST per call, own proxy cache and ports; original in
results/round10/backup), install/README.md (watchers, paths outside $HOME, fstrim, stock module speed),
install/build-bundle.sh (agent pin 97334de), guest/notify-agent 97334de. New: `bench/round10-lib.sh`,
`round10-lando.sh`, `round10-inotify.py`, `round10-net.sh`, `round10-files.sh`, `round10-modcheck.sh`,
`round10-ecore-load.sh`. The bundle was rebuilt (install/dist/krun-lab-20261214, now with the agent fix and these
notes). No change to libkrun, the guest module, Colima or Lima; lib/ = lab/round9 (sha256 c2384c12…).

After the round: guest checked before the stop (`apparmor=0` in /proc/cmdline, our module with `poll_us` 50, agent
connected over vsock 1030, host edits seen after 20 ms), the benchmark app stopped, krun stopped at 11 CPUs / 8 GiB
(colima.yaml and lima.yaml identical to results/round10/backup), context desktop-linux, Docker Desktop untouched
and running, no load or test process left, the test containers and the r10-trim volume removed by name; the Lando
proxy in the krun engine (rebuilt by `lando start`) stays. Four `limactl usernet` processes from earlier rounds
(2026-12-13 03:21 and 2026-12-14 07:08, parent 1, idle, their sockets replaced) are still running; they were not
started in this round and were left alone. Each failed start in a retry loop seems to leave one behind.

Not tested: the sleep test (planned for the lunch break), Docker VMM Lando and E-core runs in this session, a
bg-pinned krun under host load, the write set and find_warm under load, chokidar itself (its Linux backend is
`fs.watch`, which was tested).

## Round 11 (2026-12-14)

Review fixes for libkrun, the guest module and the agent, inotify events for host changes, and install bundle
fixes. Functional tests only, no benchmarks (those run separately). The user worked with Docker Desktop throughout;
it was not touched. krun started with `bench/round11-lib.sh` (`krun_start`/`krun_stop`: lab lib, notify-bin
wrapper, attr/entry 60 s, cache always, 4 queues, halt polling off, `--activate=false`, colima.yaml restored after
the stop). Results in results/round11/.

### Fixes

libkrun `lab/round11` (on lab/round9 ed9b5370):

| Commit | Change |
| --- | --- |
| 1447b526 | `long_timeouts_safe` starts false; `start()` clears it first, checks for a NULL FSEvents stream and serves agents only after the stream started (test) |
| 440d38c0 | notifier only for the first passthrough device, never for a read-only one |
| eb148b7d | agent stream with SO_NOSIGPIPE and a 1 s write timeout; a failed write clears the long timeouts and shuts the stream down (test) |
| ab47e479 | the hiprio queue gets its own worker, which does not poll |
| da9e1c54 | WRITEs over 64 KiB, and every WRITE with writeback, go to the worker instead of the vCPU |
| c5a9e173 | known directories are tracked and invalidated after lost events |
| 76e91e79 | unlink keeps no fd for an inode with other links (test: O_TRUNC open of the other name) |
| 8edcc08c | one handle-less listing per reader (listing id in the offset's high bits), at most 256, dropped on FORGET (tests with interleaved readers) |
| 701133e4 | while notified, a missing name gets a negative entry |
| b3b34ca2 | setattr time errors through `linux_error` and `stale_if_unlinked` |
| e6c6989a | forget/batch_forget close fds after the inode lock is released |
| 9cd2ad00 | dead code removed (Always-directory arm, `set_num_request_queues`, `num_request_queues = 1`, `Default` on InlineQueues), knob log at debug, bus.rs alias moved |
| 85b63c0b | inline: 0 requests served hands off to the worker; a bad descriptor chain completes with length 0 instead of a panic |
| b53b52a5 | EVENT_IDX tests, 1000 requests with 1 worker and 4 notifier threads served exactly once |
| fdea9ac8 | inotify events (below) |

`cargo test -p krun-devices --lib`: 116 passed (101 before). Guest module (guest/virtiofs-poll, on a9968e8): 3492579
`BUILD_EXCLUSIVE_KERNEL`, d0a3c07 stop polling on `need_resched()`, 8c10b83 check `connected` under the queue lock
before disabling the callback or polling, 5afc27f inotify events, f1d0edd tests and README (FLUSH and WRITEs up to
`poll_write_max` are polled; code 1000). Agent (guest/notify-agent, on 97334de): 4bf7ccb frame length 16..65536,
7b65480 no connection while more than one virtiofs tag is mounted.

Install bundle: `install.sh` passes `--cpus/--memory/--disk/--activate` (and vm and mount type) only for a new
profile or when given, restarts use a bare start (Colima saves `--activate=false` in the profile, so the old
always-pass code reactivated the context on every re-run); a running profile restarts when options are given;
the edit check now needs < 0.5 s, since without the agent the 1 s cap applies and the old 5 s limit passed anyway.
`files/provision.sh` reboots when the built module's srcversion differs from the loaded one (a new bundle's module
was built but not loaded before). `files/krunkit` without `KRUN_FS_NOTIFY`. README: "Switching from Docker
Desktop", watcher limits instead of the polling workaround, no "mountInotify fix" (that commit is upstream Colima,
and mountInotify is off), libkrun log line, `lab/round11`. Pins in build-bundle.sh: libkrun fdea9ac8, module f1d0edd,
agent 7b65480.

### inotify events for host changes

After the invalidations of a change in a directory the guest knows, libkrun sends a private message (code 1000:
parent and child node id, mask, name) through the agent to the module, which raises the events with `fsnotify()`:
on the parent with the name and, for MODIFY/ATTRIB, on the child (looked up by name if not cached). FSEvents flags
accumulate, so libkrun picks the mask from what is at the path now: gone is DELETE; renamed and there, or new with
an inode the guest does not know, is CREATE, plus MODIFY for a written file or one renamed over a name; otherwise
MODIFY or ATTRIB; ISDIR from the item flag. node's recursive `fs.watch` watches every file itself and missed deletes
and atomic saves at first: the INVAL_ENTRY drops the name before the event, and nothing finds the old inode after.
The module now notes the cached child of each INVAL_ENTRY and raises ATTRIB on it when the event names another
inode, as the nlink change of a local unlink does.

bench/round10-inotify.py, 5 repetitions, results/round11/inotify-krun-r11.txt (median / max ms, host clock):

| Host change | inotifywait | node fs.watch | round 10 krun | Docker VMM (round 10) |
| --- | --- | --- | --- | --- |
| edit in place | 5/5, 14 / 15 | 5/5, 15 / 17 | 0/5 | 5/5, 16 |
| create | 5/5, 14 / 15 | 5/5, 15 / 19 | 0/5 | 5/5, 14 |
| delete | 5/5, 16 / 20 | 5/5, 18 / 21 | 0/5 | 5/5, 13 (node 0/5) |
| atomic save | 5/5, 15 / 16 | 5/5, 17 / 20 | 0/5 | 5/5, 14 |
| rename | 5/5, 15 / 21 | 5/5, 17 / 22 | 0/5 | 5/5, 14 |
| new dir + file | 5/5, 14 / 15 | 5/5, 15 / 16 | 0/5 | node 5/5, inotifywait 0/5 |

Guest-side changes (bench/round11-guest-dupes.sh: create, append, delete, mkdir, create, rename, chmod from a second
container) give exactly the event log of the same changes on a tmpfs: no duplicates, IgnoreSelf holds
(results/round11/guest-dupes.txt). Limits: a host rename is DELETE + CREATE (no MOVED_FROM/TO pair), changes within
the 20 ms latency merge, and after dropped FSEvents libkrun invalidates but raises no events (no storm; watchers
miss those changes until the next one).

### Tests

- correctness.sh: identical to round 9 (results/round11/correctness.txt).
- probe.py: 30 samples, median 17 ms, max 56 ms, 0 missed (results/round11/probe.csv).
- Hold test (round7-hold.sh notify): identical to round 9 but for timestamps, SIGBUS on the truncated page as before
  (results/round11/hold/).
- In the guest: open `a`, `ln a b`, `rm a`, `echo new > b`: b and the open fd both read `new`, nlink 1; `stat` of a
  missing name then a guest create works; a host create after a cached negative lookup is seen
  (results/round11/guest-cases.txt). `docker run` on a bind mount reads and writes (results/round11/docker-run.txt).
- tests/poll-flip-stress.sh, 30 s: 147 flips of `poll_us` 0/50/5000, 2 × 28k write+read-back, 219 reads of 64 MiB with
  dropped caches, no kernel message (results/round11/poll-flip-stress.txt).
- tests/notify-unmount-stress.sh, 30 s, 4 writers cycling INVAL_INODE/INVAL_ENTRY/code 1000: 19932 unmount/mount
  cycles, 3.6 M writes delivered, PASS (without `slub_debug`; results/round11/notify-unmount-stress.txt). It must run
  with no process in the share: `limactl shell --workdir /` plus `systemd-run`, since `colima ssh` keeps the shell's
  working directory in the share.

### Not done / open

- Install/uninstall smoke test skipped: a fresh profile downloads the HWE kernel and builds a VM, and must not
  touch the lab profile or the context.
- The notifier is a process-wide `Once`: after a device reset it does not restart, and libkrun stays at the 1 s cap
  (safe, slower).
- A negative entry for a name that exists in another case (case-insensitive APFS) is not invalidated by FSEvents
  for the other spelling; it lasts until the entry timeout.
- install/files/krun-migrate and krun-netcheck appeared during the round (not from this round, not in the bundle).

### State after the round

New scripts: `bench/round11-lib.sh` (source from bash), `round11-module.sh` (DKMS build of the working tree in the
guest), `round11-guest-dupes.sh`. lib/ = lab/round11 fdea9ac8, sha256 e1e8529a… (copy in
results/round11/backup/libkrun-r11.dylib); round 9 dylib in results/round9/backup/libkrun-r9.dylib. Guest: module
f1d0edd (DKMS), agent 7b65480. Backups of every changed non-git file in results/round11/backup/.
The bundle was rebuilt (install/dist/krun-lab-20261214, previous tarball in results/round11/backup/install/dist/).

After the round: krun stopped, colima.yaml and lima.yaml identical to results/round11/backup, context desktop-linux,
Docker Desktop untouched (11 CPUs, 8319299584 bytes), engine inventory as at the start
(results/round11/engine-*.txt; test containers removed by name), no test process left.

## Round 12 (2026-12-14)

Four small topics: Docker volumes and container files in Finder, idle CPU, memory going back to macOS, disk
footprint. No load tests or benchmarks; Docker Desktop was running and in use and was not touched. Scripts
`bench/round12-lib.sh`, `round12-idle.sh` (3 x 60 s, host per thread, guest per process, guest interrupts),
`round12-mem.sh` (krunkit RSS and `footprint` through four steps); results in results/round12/. Backups of every
changed non-git file and of the round 11 dylib in results/round12/backup/.

### Native files: krun-files (install/files/krun-files, provision.sh)

What Lima offers: the guest agent reports listening TCP sockets and the host agent forwards each to the same port
on 127.0.0.1 of the Mac (ssh `-L` for user-v2), also for sockets bound to 127.0.0.1 in the VM. Ports below 1024 are
not forwarded without root (pkg/portfwd/listener_darwin.go; macOS needs root for them), so Samba gets a port in
44500-44999 derived from the host name (44691 for colima-krun).

| Variant | Without root on the Mac | Result |
| --- | --- | --- |
| NFSv4 (`nfs-kernel-server` bound to 127.0.0.1:2049, `insecure`) + `/sbin/mount_nfs -o vers=4,port=2049,noresvport` | yes (`mount_nfs` works for the user; `mount -t nfs` does not) | `find` over 234,000 files 2.1 s cold / 0.17 s warm, 1000 small files in 7.2 s, out 0.9 s. But no authentication (sec=sys: anyone on the Mac who reaches the port gets the export, and with `all_squash,anonuid=0` writes as root), uid mapping only via squash, no xattrs (`cp` warns on every file). Removed again (packages purged). |
| Samba (SMB3, user `krunfiles` with a random password) + `mount_smbfs` | yes | `find` over 320,000 files 20 s cold / 3.5 s warm, 1000 small files in 6.0 s, out 2.1 s, 256 MB in 1 s. Password required (wrong password and guest are refused), owner and mode of new files inherited from the folder, xattrs and Finder metadata in streams. **Chosen.** |

Layout in the VM (`krun-files.service`, `krun-files-refresh --watch` on Docker container and volume events):
`/run/krun-files/volumes/<name>` bind mounts of `/var/lib/docker/volumes/<name>/_data` (Samba with `wide links =
no` there), `/run/krun-files/containers/<name>` symlinks to `/proc/<pid>/root` (share read-only, `wide links =
yes`, `/proc`, `/sys`, `/dev` vetoed). Note: with the containerd image store `GraphDriver` is empty and the
`.../moby/<id>/rootfs` mount exists only in the container's mount namespace, so a path in the host namespace shows
an empty directory; `/proc/<pid>/root` works. Samba binds `interfaces = 127.0.0.1` (with `lo` it also bound
`::1`), SMB3 minimum, no NetBIOS; nmbd and samba-ad-dc are disabled; a policy-rc.d keeps the package's default smbd
(all interfaces, port 445) from starting before our smb.conf is in place. Checked: a new volume shows in under a
second, a removed one disappears, a started container shows, a stopped one disappears within a second, its
`/marker` file is readable, writes there are refused. From the Mac, a file created in a `www-data` (33:33, setgid
2775) volume folder comes out 33:33 `rw-rw-r--`, an edited file keeps 33:33 `rw-r-----`, `.DS_Store` and `._*` are
not written. On the Mac everything shows as the Mac user with `rwx------` (smbfs). `mount_smbfs` has the password
in its arguments for a moment; containers can reach the forwarded port through host.docker.internal, so the
password is the only gate. A restart of smbd (VM restart, `install.sh`) unmounts the shares on the Mac: run
`krun-files mount` again. Lesson: `Requires=docker.service` made the unit stop for good when Colima restarts
docker right after boot; it is `Wants=` now. `uninstall.sh` unmounts first and refuses to delete while a share
is still mounted. Samba costs about 66 MB on the root disk and 3 smbd processes (about 20 MB RSS) idle.

### Idle CPU (results/round12/idle.csv, idle-*.txt)

Measured with the Mac in normal use (the user working with Docker Desktop), krunkit process only:

| State | before: host % of one core | guest % | after: host | guest |
| --- | --- | --- | --- | --- |
| docker, no containers | 1.17 (1.15–1.20) | 0.42 | 1.63 (1.44–1.73) | 0.74 |
| + Lando proxy (traefik) | 1.48 (1.34–1.60) | 0.57 | 1.83 (1.53–2.02) | 0.94 |
| + benchmark app (mysql, redis, apache, php) | 7.25 (6.95–7.53) | 4.10 | not repeated | |

The goal (< 3 %) already holds without changes: round 9's 7.96 % was measured with the bench containers running
(same state as the last row). The difference before/after (+0.4 points) is within the noise of a busy Mac and a
fresh boot (the "after" runs were 5 minutes after boot; one extra "before" window right after a measurement script
started showed 2.50). Of the host time, 95 % is in the vCPU threads, fs/blk/net workers are at 0.00. In the guest:
lima-guestagent 0.41–0.45 % (3 s ticker plus an eBPF bind tracepoint; the tick drives port forwarding, so it was
left alone), containerd 0.21–0.23 %, dockerd 0.02–0.06 %, everything else below 0.01 %. Guest interrupts over
3 minutes: arch_timer about 100/s across 11 CPUs, IPI function calls about 20/s. With the bench containers the
cause is their health checks (5 s interval each for mysql, redis, apache: `runc exec` every few seconds, visible as
`runc` IPIs in the ipi trace); that is the projects' compose config, not the VM. Guest services: no snap, 17
running units, timers all daily or rarer. Nothing changed for idle CPU, no cmdline options proposed.

### Memory back to macOS (results/round12/mem.csv)

libkrun already has virtio-balloon with free page reporting (on by default in our base f05cc0fa) and, since
087c29ad/318b9f28/7e74485c (in the base), a macOS "replace" mode that swaps reported 2 MiB blocks for fresh memory
(`krun_set_balloon_free_page_reporting_mode`). The default mode only `madvise()`s, which on macOS does not release
pages the guest has written to. krunkit 1.3.2 never calls that function and has no option for it (`--help`, source
in krunkit/). New commit on lab/round12 (a3584814, cherry-pick of 5c19066f on `feat/balloon-replace-env-1.19`
from f05cc0fa): `KRUN_BALLOON_REPLACE=1` in the environment sets the replace mode in `krun_create_ctx()`; an
explicit API call still wins. The install wrapper sets it by default (`install/files/krunkit`). What krunkit would
need instead: one call `krun_set_balloon_free_page_reporting_mode(ctx, KRUN_FREE_PAGE_REPORTING_MODE_REPLACE)`
behind an option. The guest kernel has CONFIG_PAGE_REPORTING, `page_reporting_order` 9 (2 MiB).

krunkit RSS / `footprint` in MB, 30 s settle after each step:

| Step | round 11 lib | lab/round12 + `KRUN_BALLOON_REPLACE=1` |
| --- | --- | --- |
| 1 min after boot | 1798 / 618 | 1774 / 598 |
| after reading 3 GiB of the data disk once | 4544 / 3683 | 4352 / 3681 |
| after `drop_caches` | 4546 / 2029 | **778 / 505** |
| after a container that allocated 2 GB exited | 4183 / 1709 | **1176 / 567** |

Guest side: `krun-mem-trim.timer` (every 5 min, from 10 min after boot) runs `krun-mem-trim`, which writes the page
cache above 512 MiB to `/sys/fs/cgroup/memory.reclaim` only when the 5-minute load average is below 0.5, so a busy
VM keeps its cache. Check: after 3 GiB read, RSS 7327 MB (the guest had used its memory before); one trim run
left 527 MB buff/cache in the guest and the krunkit RSS at 1762 MB, footprint 901 MB. No change to idle CPU visible
(table above, "after" has both on). `lib/` is now lab/round12 (sha256 95aac69b…, copy in
results/round12/backup/libkrun-r12.dylib; round 11 dylib in results/round12/backup/libkrun-r11.dylib); the lab
starts it with `KRUN_BALLOON_REPLACE=1 krun_start` (notify-bin/krunkit passes the environment through).

### Disk footprint (results/round12/disk.txt)

Bundle: 93 MB unpacked, 42 MB tar.gz (lima 72 MB, colima 16 MB, libkrun 5 MB); nothing cheap to cut. Lab VM before:
root disk 19 GB sparse file with 3.5 GB allocated, data disk 40 GB with 11 GB allocated (docker images and build
cache, `docker system df`: 3.7 GB build cache). Guest root before: 4992 MB used, of that 1.3 GB apt cache, 584 MB
journal, the cloud image's 6.8.0-117 kernel with modules and headers (linux-image-virtual meta), 7.0.0-44 for our
module. libkrun's virtio-blk offers discard (2 TiB max) and punches holes in the image file: 1 GiB written and
removed, `fstrim` brought the allocation back exactly. The root file system is mounted with `discard` already
(cloud image), Lima's data disk is not (relatime only), and Ubuntu's fstrim timer runs weekly.

provision.sh now (only when the tested kernel runs): purges linux-image-virtual, linux-headers-virtual and every
6.x image, modules and headers package (keeps the 7.0 headers for DKMS), caps the
journal at 200 MB (journald.conf.d), runs fstrim daily (timer drop-in), `apt-get clean`. Effect in the lab guest:
root 4992 → 3229 MB used, journal 584 → 192 MB, apt cache 1.3 GB → 0. Host allocation of the root disk 3.5 →
3.4 GB (online discard had released most of it before), data disk unchanged at 11 GB (nothing deleted there;
the daily trim keeps it from growing after image and volume removals).

### Changed files

libkrun: `feat/balloon-replace-env-1.19` 5c19066f (on f05cc0fa), `lab/round12` a3584814 (= lab/round11 + it).
install/: `files/krun-files` (new), `files/provision.sh` (Samba, krun-files-refresh and unit, krun-mem-trim and
timer, disk section), `files/krunkit` (`KRUN_BALLOON_REPLACE=1`), `install.sh` (checks: Samba only on loopback,
trim timer active), `uninstall.sh` (unmount first, remove files/<profile>), `build-bundle.sh` (lab/round12,
krun-files), `README.md` (section "Volumes and container files in Finder", patched table). Bundle rebuilt
(install/dist/krun-lab-20261214). Applied to the lab guest: provision.sh with the guest's installed module and agent
(two runs, reboot=0 both times; idempotent). The bundle still carries module f1d0edd as in round 11.

After the round: krun stopped, colima.yaml and lima.yaml identical to results/round12/backup, context desktop-linux,
Docker Desktop untouched, test volume r12-files and container r12-c removed by name, the bench and proxy containers
back in their exited state, no krunkit/limactl process left.

## Round 14 (2026-12-14/15, on AC power, low power mode off)

Same-method comparison of krun (Colima + krunkit + lab/round12 libkrun 95aac69b, the install bundle's settings:
`KRUN_FS_NOTIFY=1`, attr/entry 60 s, cache always, 4 queues, `KRUN_BALLOON_REPLACE=1`, halt polling 0, guest
`poll_us=50`, `apparmor=0`, mem-trim timer active) against Docker VMM (Docker Desktop 4.102, engine 29.10.1), both
11 vCPUs / 8 GiB (`docker info`: 8295030784 and 8319299584 bytes). Only one engine ran during a measurement; the two
engines of a comparison ran back to back. The Mac was on AC power at 100 % for the whole run (the round started
on battery at 100 % and the charger was on by the first check), no sleep or wake in `pmset -g log` during the run.
Scripts `bench/round14-*.sh` and `round14-summary.py` (medians into results/round14/summary.csv); results in
results/round14/. Lando used its normal proxy cache key and ports in this round (`LANDO_NORMAL_PROXY=1` in
lando-on.sh), since only one engine was up at a time; `~/.lando/cache/proxyCache*` and `~/.lando/proxy/*.yml` were
backed up first and were byte-identical at the end.

### P-cores (medians of 3, min–max; bench/round14-p.sh)

Read and latency (round9-read.sh, micro.sh; µs for the lat rows, otherwise s):

| Test | krun | Docker VMM |
|---|---|---|
| getattr p50 / p90 (µs) | **2.3** / 2.5 | 4.4 / 6.1 |
| lookup_missing p50 / p90 (µs) | **0.3** / 0.3 | 6.0 / 7.3 |
| open_close p50 / p90 (µs) | **2.4** / 2.5 | 23.1 / 27.9 |
| open_read_bind_20k | **0.091** (0.091–0.093) | 0.509 (0.481–0.625) |
| stat_bind_200k | 0.132 | 0.141 |
| php_cpu_loop | 0.061 | **0.052** |
| http_static_x50 (in the app) | 3.54 | **2.49** |
| find_cold | 3.59 (3.55–9.04) | 3.42 (3.37–8.10) |
| find_warm | **0.48** | 4.10 |
| grep_warm | **1.17** | 1.81 |
| php_like_stat_10k | **0.22** | 0.76 |

The first find_cold of each engine (fresh VM, cold host cache) took 8–9 s; the median ignores it.

Write set on the bind mount (round9-write.sh, s; host edits were visible after 0 s on both):

| Test | krun | Docker VMM |
|---|---|---|
| tar_extract_22k | **8.80** (8.64–9.44) | 10.21 (10.09–10.83) |
| cache warmup | **2.32** | 3.32 |
| cache rewarm | **2.82** | 3.53 |
| npm_extract_33k | **5.30** | 6.76 |
| rm_rf_all | 10.68 (9.88–12.02) | **9.51** (9.35–9.57) |

Database and fsync (round7-db.sh, single runs as in round 8):

| Test | krun | Docker VMM |
|---|---|---|
| fio named volume: IOPS / fsync p50 / p99 (µs) | 10117 / 64.8 / 432 | **33342 / 21.4 / 181** |
| fio bind mount: IOPS / fsync p50 / p99 (µs) | **22250 / 28.8 / 69** | 6938 / 109 / 502 |
| MariaDB on a volume, 20,000 single INSERTs, flush=1 | 1.80 s | **1.08 s** |
| same, flush=2 | 0.48 s | 0.49 s |
| MariaDB 1000-row INSERTs, flush=1 / 2 | 0.67 / 0.62 s | 0.72 / 0.72 s |

HTTP (round7-http.sh, p50 ms; parallel16 in req/s):

| Path | krun | Docker VMM |
|---|---|---|
| host → static, keep-alive / close | **0.25 / 0.43** | 0.53 / 0.65 |
| host → PHP, keep-alive / close | **0.54 / 0.53** | 0.82 / 0.86 |
| host parallel16 static / PHP | 15931 / **1591** | 15013 / 1083 |
| container → container static / PHP keep-alive | **0.053 / 0.167** | 0.090 / 0.258 |

Idle CPU (round12/idle2.sh method, 3 × 60 s, % of one core; VM without containers, measured in minutes 7–10
of an idle phase after the read set; bench/round14-mem.sh):

| | krun | Docker VMM |
|---|---|---|
| host, VM processes | **1.33 / 1.33 / 1.43** | 13.98 / 14.41 (window 1 missed the VM process: 2.53) |
| guest, all processes | **0.48–0.55** | 6.72–6.84 |

Docker VMM's host share is almost all `com.docker.sailor` (12.6 %), krun's the krunkit process (1.3–1.4 %). An
earlier pass in block 1 gave the same picture (krun 1.30–1.68 %, Docker VMM 10.9–14.4 %, two of the user's own
always-restart containers running there).

### Lando (bench/lando-bench.sh, s, medians of 3)

| Test | krun | Docker VMM |
|---|---|---|
| lando_start | **4.42** | 5.66 |
| typo3_cache_flush | **2.59** | 3.07 |
| fe_first_after_flush | **0.242** | 0.323 |
| fe_warm (median 10) | 0.043 | 0.046 |
| be (median 10) | **0.037** | 0.050 |
| symfony_cache_clear | **4.51** | 5.11 |
| api_first_after_clear | **0.235** | 0.280 |
| api_warm (median 20) | 0.072 | **0.043** |
| composer_dump_autoload_cms | **2.58** | 3.42 |
| typo3_list | **0.82** | 0.93 |

The app answers its front-end and back-end pages with HTTP 500 on both engines, as in round 10, so the request
timings are error-page timings.

### Efficiency cores (bench/round14-ecore.sh)

The round 9 way for both engines: the running VM processes under `taskpolicy -b` (darwin background), lat, micro,
read (bench-fs.sh with find_cold) and the write set, three runs alone, then one run under six busy Python loops under
`taskpolicy -c background` (round 10). Each loaded step was capped at 3× the engine's own median unloaded step time
or 20 min (caps: krun lat 16 s, micro 81 s, fs 110 s, write 1200 s; Docker VMM 42 s, 62 s, 295 s, 1200 s); the
cap is checked once a second and the Python poller is slow under load, so aborts land a few seconds past the cap.

Alone (medians of 3; µs for lat, otherwise s):

| Test | krun | Docker VMM |
|---|---|---|
| getattr / lookup_missing / open_close p50 (µs) | **6.2 / 0.6 / 5.0** | 11.4 / 16.3 / 88.4 |
| open_read_bind_20k | **0.41** | 3.09 |
| http_static_x50 | 23.8 | **13.7** |
| find_cold | **21.7** (17.4–29.2) | 33.8 (24.4–46.6) |
| find_warm | **2.05** | 23.5 |
| grep_warm | **4.44** | 13.3 |
| tar_extract_22k | 181.5 (181.5–208.6) | 183.6 (180.9–239.6) |
| cache warmup / rewarm | **44.1 / 44.7** | 62.2 / 59.7 |
| npm_extract_33k | **185.7** | 219.6 |
| rm_rf_all | **64.2** | 84.0 |
| step times lat / micro / fs / write | 5.4 / 27.0 / 36.5 / 525 | 14.1 / 20.5 / 98.2 / 614 |

Under host load (one run per engine, results/round14/ecore-steps.csv):

| Step | krun | Docker VMM |
|---|---|---|
| lat | aborted after 21 s | aborted after 50 s |
| micro | 63.7 s (php_cpu_loop 0.30, stat_bind_200k 0.64, open_read_bind_20k 13.3, http_static_x50 45.9) | aborted after 71 s (php_cpu_loop 1.34, stat_bind_200k 2.37, open_read_bind_20k 9.2, then cut in http_static_x50) |
| fs (find_cold, …) | aborted after 115 s | aborted after 302 s |
| write set | aborted after 1204 s (tar_extract_22k not finished) | aborted after 1229 s (tar_extract_22k not finished) |

Both engines collapse under this load: none of the lat, read or write steps finished within 3×
its unloaded time, and neither finished one tar in 20 min. The only step that finished was krun's micro set;
there krun's CPU and stat rows are 3–4× faster than Docker VMM's, open_read_bind_20k is slower (13.3 vs 9.2 s).

### Memory (bench/round14-mem.sh; MiB)

Each engine from a stopped state: host memory in use (active + wired + compressor from `vm_stat`) with no engine
running, then after boot (+30 s), after one read set, and after 10 min idle without containers. `footprint` of
Docker VMM's VM process (`com.docker.sailor`) does not include its guest RAM (79 MiB footprint at 3 GiB RSS), so
the host-wide delta is the comparable number.

| Step | krun: krunkit RSS / footprint | krun: host in use over baseline | Docker VMM: sailor RSS / footprint | Docker VMM: host in use over baseline |
|---|---|---|---|---|
| baseline, no engine | – | 14060 | – | 14495 |
| after boot | 1779 / 600 | **+975** | 3060 / 79 | +1688 |
| after read set | 2924 / 1023 | **+1087** | 2576 / 416 | +1245 |
| 10 min idle | 2891 / 1031 | +1336 | 1418 / 78 | **+114** |

Guest view after 10 min idle: krun 505 MiB used, 809 MiB page cache; Docker VMM 402 used, 418 cache. Docker VMM gives
its guest memory back to macOS within the 10 minutes; krun keeps about 1 GiB (the mem-trim timer only trims page cache
above 512 MiB, and the free page reporting replace mode did not bring the krunkit footprint down here). The two
baselines differ by 435 MiB, which is the noise floor of the host-wide column.

Correction (round 21): the +114 MiB lies below Docker VMM's own guest used + cache (~0.8 GiB) and inside the noise,
so it does not show a near-zero idle cost. Docker VMM returns free guest memory (16 KiB page reporting) but keeps its
page cache; the sailor footprint column misses the guest RAM and is not comparable with krun's. Best estimate at
10 min idle: Docker VMM ~0.9 GiB, krun 1.9–2.9 GiB.

### Start times (bench/round14-start.sh and the starts of the other blocks; s)

| | krun | Docker VMM |
|---|---|---|
| VM start until `docker info` answers (7 / 6 starts) | 9.06–9.91, median 9.28 | 2.75–4.95, median 3.68 |
| `docker run --rm alpine true`, median of 10 (4 sets) | **0.135–0.148** | 0.243–0.266 |

In one set Docker VMM's first container after the start took 30.3 s although `docker info` already answered and the
image check before it had passed; the other nine took 0.24 s.

### Lando proxy on 80/443 with krun (bench/round14-proxy.sh, results/round14/proxy.txt)

Docker Desktop quit, Lando's normal proxy cache (`80`/`443`). `lando start` on krun bound the proxy to
127.0.0.1:80 and :443 in the krun engine (Lima's port forward). From the Mac with normal name resolution
(`*.lndo.site` → 127.0.0.1): in the first seconds after `lando start` Traefik had no routes yet and answered 404;
a few seconds later http://<app host>/ and https://<app host>/ answered through krun with `server: Apache`,
`x-powered-by: PHP` (the app's own 500, as inside the engine), TLS with the Lando development CA certificate. Lando
proxy files byte-identical afterwards.

### Notes

- `round9-lib.sh` takes its result directory from `R9_RESULTS` and `lando-on.sh` takes `LANDO_PROXY_BACKUP` and
  `LANDO_NORMAL_PROXY`; the defaults are unchanged.
- Quitting "Docker" can leave the dashboard ("Docker Desktop") running without the engine; `vmm_down` in
  round14-lib.sh quits that app too.
- The first krun start of the round left its `lima-driver-krunkit` process running (parent 1, idle) after the VM
  stopped; the later starts and stops did not. It was killed by PID at the end.

After the round: krun stopped, colima.yaml and lima.yaml identical to results/round14/backup, Docker Desktop quit,
context desktop-linux, Lando proxy cache and files identical to the backup, no load or test process left, the test
containers and volumes removed by name.

### Round 14b: network, vCPU, DAX, Docker socket, memory (results/round14b, bench/round14b-*.sh)

Plan: results/round14/plan-dax-net-vcpu.md. krun with the bundle settings (round14-lib.sh `krun_up`), AC power. Medians
of 3 unless noted; Gbit/s for throughput, ms for latency.

| Network | baseline | N1 `offloading=true` | N1 + N2 MTU 65520 | Docker VMM |
| --- | --- | --- | --- | --- |
| Mac → container (1 GiB over a published port) | 4.87 | **14.8** | 15.7 | 3.48 |
| container → Mac (2 GiB via host.docker.internal) | 4.79 | **22.8** | 25.9 | 18.9 |
| internet download (1 run, link-bound) | 0.113 | 0.112 | 0.104 | 0.108 |
| `docker pull node:22-bookworm` (s, 1 run) | 36.6 | 35.9 | 37.9 | 38.8 |
| HTTP Mac → PHP keep-alive p50 (ms) | 0.534 | 0.531 | 0.542 | 0.78 |
| HTTP Mac → PHP parallel16 (req/s) | 1545 | 1522 | 1349 | 1091 |

N1 (one line in the krunkit wrapper: append `,offloading=true` to the virtio-net device) is a 3–5× gain in both
directions (Mac → container now 4× Docker VMM, container → Mac 1.2×), no HTTP latency change, gvproxy CPU per run 61 → 37 s. Adopt in `install/files/krunkit`. N2 adds 5–15 % on top
but needs a Lima patch (Colima wipes `_lima/_networks` on start, so a hand-started `limactl usernet --mtu` only works
with a `limactl` restart, `krun_relima_mtu` in round14b-lib.sh) and gives the shared `user-v2` network a 65520 lease:
drop for now.

vCPU (V1–V3, bench/round14b-wake.sh, round14b-vcpu.sh): cross-vCPU pipe ping-pong (`perf bench sched pipe`) 9.8 µs
on krun vs 4.5 µs on Docker VMM; with `KRUN_HALT_POLL_US=50` 4.1 µs, i.e. the gap is the wakeup of a halted vCPU and
halt polling closes it (Python pipe pinned to two vCPUs 9.96 → 8.52 µs, Docker VMM 9.36). Pinned to one vCPU 1.6 vs
1.3 µs. With 8 or 5 vCPUs (no polling) the pinned cross-vCPU case gets worse (21 µs) and pipe_any stays 10.1 µs.
11/8/5 vCPUs on micro and find/grep/php_like_stat: within noise (grep_warm 1.12 / 0.96 / 1.30 s, find_cold 2.91 /
2.55 / 2.91 s). THP `always`: no gain, http_static_x50 3.68 → 4.30 s. Keep 11 vCPUs and `madvise`. Halt polling stays
off by default (round 8: idle CPU 1.5 → 3.5 % of a core, share collapse on oversubscribed E-cores); its effect on the
P-core suite was not measured this round.

DAX (libkrun `lab/round14-dax` = lab/round12 + upstream 2c7689f8 + 6c7b5d4a + a 5-line `KRUN_FS_DAX_MB` knob, test
dylib only): the 4 GiB window works on HVF, correctness.sh identical to round 11, host truncate under a guest mmap gives
SIGBUS in the guest process and no VM crash. But every read path is slower: 20k PHP files cat cold 2.87 vs 1.69 s,
warm 2.45 vs 0.50 s, grep_warm 2.35 vs 0.86 s; only a 1 GiB file cold read wins (0.365 vs 0.464 s), and krunkit RSS after the reads is 2269 vs 2588 MiB (guest page
cache 589 vs 773 MiB). Unmounting the
share after DAX use hangs in `virtio_fs_drain_queue`, and a `WARNING: fs/dax.c:415` comes from the notify agent's
reverse invalidation. Drop.

Docker socket (S1 `portForwarder: grpc`): `_ping` p50 0.30 → 0.23 ms (Docker VMM 0.94), `docker version`/`ps`/`exec`
and `lando php -v` unchanged (17 / 27 / 37 / 520–530 ms, CLI-bound), HTTP through published ports and forwarded
throughput unchanged, 200 sequential `docker ps` without a failure on both. Not worth a config change: adopt later at
most.

Memory: free page reporting is negotiated (virtio-balloon feature bit 5, `page_reporting_order` 9 = 2 MiB) and works,
but it only reports free blocks of 2 MiB. After the read set the krunkit footprint is ~1020 MiB; `krun-mem-trim`
(cache 992 → 569 MiB) gives back 19 MiB, `drop_caches` 68 MiB more, because the freed page cache sits in < 2 MiB
fragments (~930 MiB in orders 0–8 per /proc/buddyinfo). `vm.compact_memory=1` then gives back 297 MiB within a minute
(footprint 998 → 701 MiB). The trim timer also first runs 10 min after boot. Cheapest fix: one line
`echo 1 > /proc/sys/vm/compact_memory` after the reclaim in krun-mem-trim (install/files/provision.sh), optionally
`OnBootSec=3min`; not implemented.

After the round: krun stopped, Docker Desktop quit, context desktop-linux; lib/libkrun.1.dylib (95aac69b),
notify-bin/krunkit, install/files/krunkit, colima.yaml and lima.yaml identical to results/round14b/backup/start.sha256;
Lando proxy files identical; images pulled by the tests removed by name; no lima/krunkit/test process left.
`round14-lib.sh` takes `R14_RESULTS`, `restart-krun.sh` takes `KRUN_LAB_LIB_DIR`; the defaults are unchanged.

## Round 15 (2026-12-15, on AC power, low power mode off): krun start time and the stop path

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

## Round 16: idle memory (2026-12-15, battery, user working on the Mac)

`bench/round16-mem.sh`, data `results/round16/mem.csv` (30 s samples), `mem-floor.csv` (variant B),
`mem-host-baseline.csv`. Throw-away profile from the 20261215 bundle (11 vCPU = installer default, 8 GiB, no
context switch), VM restarted, read set lat + bench-fs.sh (no bench app) plus one `tar` of the whole corpus (1.5 GB
read, page cache 2.06 GiB; the read set alone filled only ~0.5 GiB, below the trim's 512 MiB threshold), then 15 min
idle. Per-process numbers (krunkit footprint) are the reliable ones; host in use moved by several hundred MiB with
the user's work and is listed for completeness only. `free_2m_blocks` in mem.csv counts only orders 9-10 (the
kernel has orders up to 13; fixed in the script afterwards, mem-floor.csv is correct).

| idle since | krunkit footprint (MiB) | guest Cached / MemFree (MiB) | krun-mem-trim runs |
|---|---|---|---|
| boot | 577 | 519 / 7127 | 0 |
| after read (0 s) | 2204 | 2059 / 5211 | 0 |
| 120 s | 2216 | 2095 / 5205 | 0 |
| 150 s | 856 | 509 / 6793 | 1 (3 min after boot) |
| 480 s | 829 | 509 / 6790 | 2 |
| 600 s (10 min) | 823 | 509 / 6790 | 2 |
| 780 s | 820 | 509 / 6782 | 3 |
| 900 s | 571 | 264 / 7376 | 3 |

Guest load5 stayed at 0.02-0.20, so the trim ran at every timer tick (OnBootSec 3 min, then every 5 min); each run
compacted (`compact_migrate_scanned` up). One trim returned 1.36 GiB within 30 s; what stays is the 512 MiB cache the
trim keeps by design. The drop at 870-900 s (Cached 509 -> 264, footprint -255 MiB) came 15 min after boot together
with `systemd-tmpfiles-clean`; cause not verified. Variant B (manual trim, drop_caches, compact_memory) from there:
footprint 572 -> 571 -> 543 MiB, the boot level.

Compared with round 14 (10 min idle, smaller read set): krun footprint 1031 MiB, now 823 MiB after twice the page
cache (+246 MiB over boot, round 14 +417). Docker VMM's +114 MiB host in use is not directly comparable (its
footprint excludes guest RAM, host in use is noisy today: +1403 MiB at 10 min against a baseline taken without the
VM, while the footprint was 823). The cached part of the gap is closed; the rest is the 512 MiB keep and the
~575 MiB a booted guest costs.

## Round 16: block flush (2026-12-15, battery, low power mode off, user working on the Mac)

libkrun branch `lab/round16-blk-flush` (on `lab/round12`): `183d9b83` optional poll window in the virtio-blk worker
(`KRUN_BLK_POLL_US`, default 0 = unchanged), `01ee74e3` FLUSH coalescing (skip the fsync of a FLUSH when no write,
discard or write-zeroes ran since the last sync started). Scripts `bench/round16-blk-host.sh` (host fsync floor),
`round16-blk-lib.sh` (test dylib into an ignored dir, installed `lib/` untouched), `round16-blk.sh stats|ab|crash`.
Data `results/round16/blk-host.csv`, `blk-stats.csv`, `blk.csv`, `blk-sanity.csv`, `blk-crash.csv`. The worker
counters came from a throw-away build (lab/round12 + `results/round16/raw/stats.patch`, not committed).

### Where the time goes

Host floor next to the data disk image (python loop, 3000 rounds, p50): 4 KiB pwrite 2.3 µs, pwrite + fsync
18.5 µs, fsync with nothing dirty 0.3 µs, pwrite + F_FULLFSYNC 1.8-2.9 ms. A guest FLUSH is the plain fsync.

Worker counters (installed code, one boot) per guest operation:

| | fio volume randwrite+fsync | MariaDB single INSERT, flush=1 |
|---|---|---|
| wall time per op | 97.9 µs | 97 µs |
| requests per op | 1.27 writes + 1.13 FLUSH | 1.14 writes + 1.09 FLUSH |
| worker busy per op | 51.1 µs (pwritev 16.0 µs, fsync 26.7 µs each) | 33.1 µs (pwritev 3.8, fsync 26.0) |
| worker wakeups per op | 2.41 | 2.25 |
| idle gap between completing and the next kick | 84 % 10-25 µs, 8 % 25-50 µs | 48 % 10-25 µs, 45 % 25-50 µs |
| FLUSH with nothing written since the last sync | 4 of 173 798 | 181 of 21 726 (0.8 %) |
| drains holding two or more FLUSHes | 0 | 0 |

The guest never has two FLUSHes queued (ext4 waits for each write before its FLUSH, jbd2 waits for each FLUSH), so
coalescing has nothing to merge, and the rare clean FLUSH costs 0.3 µs on the host anyway. The time is the fsync
(~27 µs, a hard floor while a FLUSH means fsync) plus ~2.4 sleep/kick/wakeup round trips per operation. Docker VMM's
21 µs guest fsync p50 leaves almost nothing above the host pwrite + fsync floor (18.5 µs), so it very likely does
not pay one full host fsync per guest flush (not verified).

### A/B (interleaved A, B, P50 x3, then A2, P200 x3; fresh boot each; median [runs])

A = installed lib (95aac69b), B = test lib with coalescing only (poll 0), P50/P200 = test lib with
`KRUN_BLK_POLL_US=50`/`200`.

| test | A | B | P50 | A2 | P200 |
|---|---|---|---|---|---|
| fio volume IOPS | 13625 [13437 14284 13625] | 13973 [13973 14098 13795] | **16801** [16342 16801 16935] | 13521 [13521 14028 13077] | 15878 [15906 15878 15844] |
| fio volume fsync p50 µs | 57.6 [58.1 57.1 57.6] | 57.1 | **48.9** [49.4 48.9 48.9] | 58.1 | 50.4 |
| fio volume fsync p99 µs | 193.5 [197.6 185.3 193.5] | 191.5 | **169** [166.9 169 169] | 195.6 | 173.1 |
| fio bind IOPS (virtiofs, not touched) | 30185 [23098 30185 31531] | 29324 | 25979 [25979 19651 31128] | 30585 | 27768 [13525 30570 27768] |
| fio bind fsync p50 / p99 µs | 25.5 / 41.2 | 25.5 / 42.2 | 25.5 / 41.2 | 25.7 / 40.7 | 25.7 / 41.2 |
| MariaDB 20k single INSERTs flush=1 s | 1.80 [1.80 1.81 1.77] | 1.80 [1.84 1.74 1.80] | **1.62** [1.53 1.65 1.62] | 1.84 [1.84 1.87 1.81] | 1.65 [1.78 1.65 1.58] |
| MariaDB single flush=2 s | 0.50 | 0.49 | 0.48 | 0.51 | 0.51 |
| MariaDB extended flush=1 / =2 s | 0.68 / 0.61 | 0.67 / 0.62 | 0.66 / 0.61 | 0.68 / 0.65 | 0.67 / 0.65 |

The bind mount rows are virtiofs and only show the day's noise. Sanity (first run of each variant,
`blk-sanity.csv`): container start x10 median 0.135-0.140 s, round7-write.sh on a volume (tar 22k, npm 33k, rm -rf)
within ±0.05 s across A, B, P50, P200 except one A2 tar outlier (1.51 s vs 1.25).

Poll 50 µs: fio volume +23 % IOPS, fsync p50 -15 %, MariaDB flush=1 -10 %; 200 µs is no better. Coalescing alone:
nothing. Gap left to Docker VMM (33k IOPS, 1.08 s): the fsync per FLUSH. The pwritev cost in fio (16 µs vs 2.3 µs on
a small host file) is open.

Crash check (`blk-crash.csv`, P50 lib): 4 writers in a container `dd conv=fsync` numbered 4 KiB records on a named
volume and report each after its fsync; krunkit killed with SIGKILL after 593-3287 reports, fresh boot: 10/10 runs,
every reported record present (0 missing of 900-3639), 0-3 unreported records also present. This covers a VMM
crash; host page cache survives it, so power loss is covered only by the code argument (a FLUSH still completes only
after an fsync that started after all earlier writes completed; the poll window does not change request order).

Verdict: poll window adopt for the lab build (`KRUN_BLK_POLL_US=50` in the krunkit wrapper, ~23 lines, upstreamable
as an opt-in like the virtiofs `POLL_TIME`; costs up to 50 µs of spinning per I/O burst, none when idle); coalescing
drop (no measurable effect, extra state to carry). After the round: krun stopped (last boot on the installed lib),
lib/libkrun.1.dylib 95aac69b, notify-bin/krunkit, colima.yaml and lima.yaml unchanged, context desktop-linux, libkrun
back on lab/round12.

## Round 16: migration from Colima, disk space check, way back (2026-12-15)

Install bundle only (`install/`): `krun-migrate --from colima[:PROFILE]`, a space check in every copy, and
`krun-unconfigure` / `krun-configure`. Self-test without a VM: `install/tests/krun-migrate-selftest.sh` (space
formula, engine version compare, Colima layout detection on fake trees, 20/20 ok).

Colima layout (0.9+, read from the Colima source): Docker data lives on a separate raw ext4 disk
`$COLIMA_HOME/_lima/_disks/colima[-PROFILE]/datadisk` (Lima additional disk, label `lima-colima-PROFILE`), bind
mounted to `/var/lib/{docker,containerd,rancher,cni,ramalama}` in the guest; the image store is containerd's
(`containerd-snapshotter: true`). Colima 0.8 kept everything on the VM disk (`diffdisk`); vmType `qemu` stores
qcow2. The krun profile uses the same layout, so the data disk of a stopped Homebrew profile can be swapped in.

Strategy: an APFS clone (`cp -c`) of the source data disk replaces the stopped krun profile's data disk; the old
one stays as `datadisk.before-migrate` (or is deleted with `--replace`). Only when: raw data disk, runtime docker,
same storage driver, source engine not newer than krun's, same APFS volume, krun profile empty (or `--force`).
Colima resizes a data disk only when `disk:` in colima.yaml changes, so krun-migrate grows a smaller clone with
`limactl disk resize`; Lima's boot script grows partition and ext4. Anything else copies volumes and images
through containers like the Docker Desktop path. Images are pulled by digest (with the containerd store local
builds have a RepoDigest too) and copied with save/load when that fails. Space: needed bytes from
`docker system df -v` (volumes, images at unpacked size) against the Mac and the krun VM's data disk; at least
max(10 % of the copy, 5 GiB) must stay free.

End to end (throw-away Homebrew Colima 0.10.3 / Lima 2.3.1 profile, vz, engine 29.5.2; throw-away krun profile,
engine 29.5.2): copy path (volume named) and clone path both kept the volume checksum (sha256 over all files
`dfb43de1...`), its label and the local-only image; the clone took 21 s end to end, brought a running container
with restart policy along, grew 20 -> 30 GiB, and the Homebrew profile started again afterwards with unchanged
data next to the running krun VM. Forced space abort:
`space on the krun VM's data disk: needs 30.0 GiB, 27.7 GiB free` -> `not enough space ...` exit 1.
`krun-unconfigure` stopped the VM and restored the recorded context (`desktop-linux`), `krun-configure` brought
it back, data intact. Docker Desktop path: Docker Desktop was not running, only its "cannot reach" message
checked. Note: `colima delete` keeps the data disk unless `--data`.

## Round 16: integration (2026-12-15, battery then AC, user working on the Mac)

Adopted into the install bundle (`install/dist/krun-lab-20261215.tar.gz`) and the lab profile:

- libkrun `lab/round16` `6e303f07` (= `lab/round12` + "virtio/block: optionally poll the queue before sleeping");
  `install/files/krunkit` and `notify-bin/krunkit` default `KRUN_BLK_POLL_US` to 50.
- Lima `lab/round16` `ef9c35cf` (= `lab/round15` + "driver/external: start the driver server in its own process
  group" + the unlock warning fix below). Colima stays `lab/round15` `4bfcd2a`.
- Disk lock in both wrappers: each non-ISO `virtio-blk` image is opened on an inherited fd and locked with
  `lockf -s -t 10`; a second krunkit on the same disk exits 75 ("in use by another krunkit"), self-test
  `install/tests/krunkit-lock-selftest.sh`.
- Lab profile: `lima/_output` rebuilt with `bench/round15-build-lima.sh` (previous binaries in
  `results/round16/raw/lima-output-r15/`); `lib/libkrun.1.dylib` replaced by `mv` of a new signed file built with
  `bench/round16-blk-lib.sh` (round 12 dylib kept as `results/round16/raw/libkrun-r12.dylib`).

Tests: `cargo test -p krun-devices --lib` 116 ok, `--features blk` 119 ok; `go test ./pkg/driver/external/...` ok;
both `install/tests` self-tests ok. End to end with a throw-away profile (data `results/round16/integration/`):
install 11/11 checks, re-run 11/11 in 12 s, docker run, krun-files mount/unmount, unconfigure/configure round trip.
The krunkit process had `offloading=true`, `KRUN_BLK_POLL_US=50`, the lock fds on both disks, driver pgid = pid.

| Check | Result |
| --- | --- |
| 10 stop/start right after install (Mac awake) | stops 2.3-5.1 s, starts 5.8-6.8 s, no `drv.sock`/timeout, no krunkit left |
| SIGTERM to the process group of `colima start; sleep 600` (during start ×2, after start ×1), then stop | 3/3 clean (3.2-6.9 s), no krunkit, hostagent or driver left |
| second wrapper on the running VM's disks | exit 75 after 11 s, VM untouched, docker still works |
| SIGKILL hostagent, then start | Lima force-stops the orphaned driver, never two krunkit-bin (0.2 s samples), guest ext4 only journal replay, no errors |
| fio volume randwrite fsync=1 30 s | 17472 / 13116 / 10070; interleaved A/B: poll 0 15572 / 13341, poll 50 15844 / 16801 |
| `docker run --rm alpine true` | 0.10-0.11 s |
| start (stop to `colima start` done) | 5.8-7.0 s |

The fio numbers were taken with the user working on the Mac; they are noisy and only show that nothing regressed.
A first 10× series ran into clamshell sleep (lid closed on battery, 08:55-09:37): two runs took 21 s and
329/1079 s while the Mac slept. Nothing failed, and the series was repeated under `caffeinate`.

`Failed to unlock disk colima-<profile>` (printed by `uninstall.sh` in the migration test) is upstream Lima and
not caused by the wrapper lock: `StopForcibly` (`limactl delete --force`, `limactl stop -f`) removes each
additional disk's `in_use_by` symlink and warns when it is missing, which is always the case after a clean stop.
Reproduced on a stopped profile with no krunkit running; `uninstall.sh` on a running profile prints nothing.
Same code in Lima v2.3.1. Harmless; fixed afterwards, see below. After `uninstall.sh` a `limactl usernet` process and an ssh mux of the deleted
profile stayed behind (killed by hand; not checked whether older bundles do the same).

Fixed afterwards: Lima `lab/round16` `ef9c35cf` ("instance: do not warn when an unlocked disk has no in_use_by
link") ignores `fs.ErrNotExist` in `StopForcibly` and still warns on any other error. The bundle pin is now
`LIMA=ef9c35cf`, the bundle was rebuilt and `lima/_output` rebuilt with `bench/round15-build-lima.sh`. Throw-away profile from the
new bundle: install 11/11, docker run, stop, `uninstall.sh` on the stopped profile without the warning
(`results/round16/integration/unlock-fixed.txt`); no `limactl usernet` or ssh mux left behind this time.

## Round 17: pwritev in the block worker (2026-12-15, AC power, Mac idle)

Question from Round 16: the virtio-blk worker spent 16.0 µs per `pwritev` under fio 4 KiB randwrite + fsync on a
named volume, 3.8 µs under MariaDB single INSERTs, 2.3 µs for a python 4 KiB `pwrite` next to the image.

**Answer: host page cache misses on partial 16 KiB pages.** APFS on Apple silicon caches files in 16 KiB pages. A
write that does not cover a whole page makes the kernel read that page first, synchronously, when it is not cached:
~80 µs per page, fsync or not, whatever the open flags. The guest writes in 4 KiB ext4 blocks, so every first write
to a page the host has not cached since it was last evicted pays that read. MariaDB was cheap because its pages were
already cached (fio had just run in the same boot); the python floor wrote a small file it had just created.

Guest trace (throw-away dylib: `lab/round16` + `results/round16/raw/stats.patch` + `results/round17/raw/trace.patch`,
one line per data disk write and FLUSH; `bench/round17-blk.sh trace|analyze`, `results/round17/trace-*.csv`):

| boot / phase | writes | mean µs | writes into a 16 KiB page not touched since boot | their mean µs | share of writev time |
| --- | --- | --- | --- | --- | --- |
| T0 (host cache as found) fio first run | 214 932 | 14.6 | 18 478 (8.6 %) | 135 | 80 % |
| T0 fio second run, same boot | 257 845 | 3.2 | 7 | - | - |
| T0 MariaDB 20k single INSERTs | 22 542 | 3.1 | 298 | 5.8 | 3 % |
| TA (image evicted from host cache) fio first run | 156 461 | 42.0 | 17 479 | 343 | 91 % |
| TB (evicted, write readahead 256 KiB) fio first run | 279 522 | 3.8 | 18 482 | 5.0 | 9 % |

Those first-touch writes are the jbd2 journal (8 and 12 KiB writes across page boundaries, sequential, one per
commit) and fio's data blocks. Writes into host holes were rare (2 064) and cheap (6 µs mean). FLUSH stayed at
23-28 µs throughout.

Host micro benchmark (`bench/round17-host.sh` with `bench/round17-pwbench.c` on scratch files next to the image,
2 reps, median; `results/round17/host.csv`):

| case | pwritev p50 / p90 / mean µs |
| --- | --- |
| 4 KiB random, page cached | 2.2 / 2.5 / 2.3 |
| 4 KiB random, allocated but not cached | 80.8 / 154 / 95.5 |
| same without fsync | 78.0 / 82.9 / 76.2 |
| same on an `F_NOCACHE` fd | 81.4 / 186 / 97.7 |
| 12 KiB as 3 iovecs, not cached | 82.5 / 136 / 96.9 |
| whole 16 KiB page, not cached | 3.7 / 4.8 / 4.0 |
| sparse file, first write into holes (then 2nd pass) | 2.5 / 85.3 / 28.9 (2.2 / 2.5 / 2.3) |
| `F_PREALLOCATE`d (unwritten extents), first write | 2.5 / 83.7 / 28.4 |
| APFS clone of a cached file (fsync p99 149 µs) | 80.0 / 143 / 91.5 |
| 12 KiB sequential journal-like stream, not cached | 79.7 / 88.6 / 90.7 |
| same with `F_RDADVISE` 64 KiB / 256 KiB ahead | 2.9 / 112 / 24.1 and 2.8 / 3.3 / 6.4 |
| same, cached | 2.7 / 3.0 / 2.7 |

Cold-cache runs use `pwbench <file> evict` (msync `MS_SYNC|MS_INVALIDATE` over a read-only mapping: writes back,
then drops the file's pages; no sudo, VM stopped). Trap: `lseek(SEEK_DATA)` on the 40 GiB image after eviction
took ~70 ms per call (a first trace with it in the write path ran fio at 14 IOPS), so never use it per request.

**Fix: write readahead.** libkrun `lab/round17-pwritev` `8789ee55` (on `lab/round16`), +97/-3 lines including a unit test: with
`KRUN_BLK_WRITE_RA_KB` set and a raw image, the worker tracks up to four sequential streams of writes below 16 KiB
and issues `F_RDADVISE` for the next window when a stream gets within half a window of the advised end. Reads only,
asynchronous, advisory; write and FLUSH paths untouched. Writes of 16 KiB and more are ignored, so image pulls and
other large sequential writes read nothing extra.

A/B, fresh boot each, image evicted from the host cache before every boot, 3 runs interleaved (`bench/round17-blk.sh
ab`, `results/round17/ab.csv`; A = test dylib with `KRUN_BLK_WRITE_RA_KB=0`, B = 256). Cold = first run after boot,
warm = second run in the same boot. Median [runs]:

| | A off | B 256 KiB |
| --- | --- | --- |
| fio volume IOPS cold | 13 785 [13 806 13 785 6 411] | **15 611** [15 611 15 594 15 680] |
| fio volume fsync p50 / p99 µs cold | 50.4 / 330 [326 330 1 532] | 51.5 / **181** [177 183 181] |
| fio volume IOPS warm | 16 331 [16 331 16 345 15 712] | 15 992 [16 109 14 207 15 992] |
| fio volume fsync p50 / p99 µs warm | 49.9 / 167 | 50.9 / 169 |
| MariaDB 20k single INSERTs flush=1 s cold | 1.78 [1.78 1.84 1.76] | **1.66** [1.66 1.68 1.60] |
| MariaDB 20k single INSERTs flush=1 s warm | 1.65 [1.65 1.59 1.72] | 1.65 [1.67 1.65 1.62] |

With readahead the cold runs reach the warm numbers; warm runs are unchanged within noise. fio's random data writes
also became cheap because fio lays out its file with sequential 4 KiB writes, which the readahead follows.

Verdicts:

- Write readahead: **adopt** for the lab build. Disk space 0. Cost: one fork commit, one wrapper line
  (`install/files/krunkit` and `notify-bin/krunkit` now default `KRUN_BLK_WRITE_RA_KB` to 256; ignored by older
  dylibs). Downsides: up to 256 KiB of extra host reads per stream that stops, page cache use for pages the
  read-modify-write would have read anyway, one `fcntl` per 128 KiB of a stream; random writes into uncached pages
  stay slow; macOS only; a heuristic upstream would want to discuss. It only matters when the host has evicted the
  image (after a Mac restart, under memory pressure, or the first pass through the journal).
- Preallocating the data disk (`F_PREALLOCATE`, fallocate): **drop**. Unwritten preallocated extents behave like holes
  (same 28 µs mean on first write) and the cost is up to the full disk size on the Mac.
- iovec count / alignment / open flags (`F_NOCACHE`, `O_SYNC`): **drop**, no effect; only covering whole 16 KiB pages
  helps, which would need 16 KiB filesystem blocks in the guest.
- APFS clone CoW: **drop**, a clone is one more uncached copy (first write per page 80 µs, then cached); nothing to fix.
- fsync interleaving: **drop**, the miss costs the same without fsync.

To integrate: pin libkrun to `lab/round17-pwritev` `8789ee55`, rebuild the bundle and the lab `lib/libkrun.1.dylib`,
and add the readahead to the libkrun row in `install/README.md`. Not done here; the installed lab state is unchanged.

## Round 18: VZ vs Docker VMM vs krun (2026-12-15/16, on AC power, low power mode off)

The round 14 suite again, now with three engines, because the Gatsby `.cache` directories in the bench trees `pk`
and `pk-storm` were deleted (find/grep numbers are not comparable with round 14) and the krun lab state changed.
Engines, each 11 vCPUs / 8 GiB, only one running during a measurement, the engines of a comparison back to back:

- **krun**: lab profile `krun` (Colima `v0.10.3-29-g16fc9e2`, Lima `lab/round16` `ef9c35cf`, libkrun
  `lab/round17-pwritev` `8789ee55`, `lib/libkrun.1.dylib` sha256 `1a686925`), started by `krun_up` with the bundle
  settings. Checked in the running krunkit: `KRUN_BLK_POLL_US=50`, `KRUN_BLK_WRITE_RA_KB=256`, virtio-net
  `offloading=true`, lsof shows `lib/libkrun.1.dylib`. Guest kernel 7.0.0-44, engine 29.5.2, docker started on
  demand, mem-trim with `compact_memory` (timer 3 min).
- **Docker VMM**: Docker Desktop 4.102.0 (247973), engine 29.10.1, settings untouched.
- **VZ**: Homebrew Colima 0.10.3 / Lima 2.3.1, throw-away profile `vz` in its own `COLIMA_HOME`:
  `--vm-type vz --mount-type virtiofs --cpus 11 --memory 8 --disk 40`, Rosetta off, home directory mounted
  writable (`~ type virtiofs (rw,relatime)`, Lima offers no cache option for virtiofs), Ubuntu 24.04 kernel
  6.8.0-117, engine 29.5.2, docker context `colima-vz`. Deleted after the round.

macOS 27.2.1 (26B131), M3 Pro (5 P + 6 E cores), 36 GiB. AC power at 100 % for the whole run, no sleep or wake in
`pmset -g log`. Scripts: `bench/round18-run.sh <block> <engine>` runs `round14-<block>.sh` with `round18-lib.sh`
(vz as a third engine: `vz_up`/`vz_down`, `ctx_of vz`, `vm_pids vz`, ...; results in results/round18),
`round18-all.sh` (order of the night), `round18-lando.sh` (Lando part only), `round18-summary.py` (medians into
results/round18/summary.csv). Lando proxy cache and `proxy/*.yml` were backed up first and were byte-identical at
the end.

### What changed since round 14

krun: libkrun round 17 (virtio-blk polling 50 µs, write readahead 256 KiB), virtio-net offloading, disk lock in the
wrapper, Lima round 16, docker on demand, mem-trim with compaction. Its numbers moved where those changes act:
fio on a named volume 10117 → 13765 IOPS, fsync p99 432 → 214 µs, MariaDB single INSERTs 1.80 → 1.66 s, VM start
9.28 → 6.83 s (median). Everything else within noise of round 14 (latency, open/read, write set, HTTP, Lando).
find/grep are faster on all engines because the trees lost their `.cache` directories. Docker VMM reproduces its
round 14 numbers.

### P-cores (medians of 3, min–max; bench/round14-p.sh)

Read and latency (µs for the lat rows, otherwise s):

| Test | krun | Docker VMM | VZ |
|---|---|---|---|
| getattr p50 / p90 (µs) | **2.6** / 2.6 | 4.5 / 5.6 | 24.0 / 26.6 |
| lookup_missing p50 / p90 (µs) | **0.3** / 0.3 | 6.0 / 7.0 | 24.5 / 27.1 |
| open_close p50 / p90 (µs) | **2.5** / 3.0 | 23.4 / 26.0 | 64.4 / 66.4 |
| open_read_bind_20k | **0.092** (0.091–0.095) | 0.586 (0.552–0.664) | 2.44 (2.44–2.48) |
| stat_bind_200k | **0.142** | 0.143 | 0.206 |
| scandir_bind_2k | **0.010** | 0.011 | 0.27 |
| php_cpu_loop | 0.058 | 0.066 | 0.057 |
| http_static_x50 (in the app) | 3.86 | **2.59** | 6.32 |
| find_cold | **2.28** (2.20–2.81) | 3.57 (3.35–7.82) | 14.7 (14.7–16.7) |
| find_warm | **0.47** | 3.79 | 14.8 |
| grep_warm | **0.86** | 1.83 | 5.28 (4.65–12.3) |
| php_like_stat_10k | **0.23** | 0.75 | 0.82 |

Write set on the bind mount (s; host edits visible after 0 s on all three):

| Test | krun | Docker VMM | VZ |
|---|---|---|---|
| tar_extract_22k | **8.96** (8.85–9.03) | 10.24 (10.14–10.92) | 18.13 (17.97–18.28) |
| cache warmup / rewarm | **2.45 / 2.90** | 3.18 / 3.43 | 4.16 / 4.42 |
| npm_extract_33k | **5.19** | 6.36 | 11.32 |
| rm_rf_all | 9.59 | **9.51** | 12.29 |

Database and fsync (single runs):

| Test | krun | Docker VMM | VZ |
|---|---|---|---|
| fio named volume: IOPS / fsync p50 / p99 (µs) | 13765 / 49.4 / 214 | **34016 / 21.4 / 136** | 12517 / 56.6 / 363 |
| fio bind mount: IOPS / fsync p50 / p99 (µs) | **27906 / 28.5** / 54 | 6822 / 110 / 485 | 13603 / 35.1 / **40** |
| MariaDB on a volume, 20,000 single INSERTs, flush=1 | 1.66 s | **1.08 s** | 1.80 s |
| same, flush=2 | 0.52 s | 0.50 s | 0.53 s |
| MariaDB 1000-row INSERTs, flush=1 / 2 | 0.70 / 0.65 s | 0.74 / 0.70 s | 0.69 / 0.66 s |

Docker VMM's named-volume lead is a durability trade-off: its raw disk backend acknowledges a guest FLUSH without
any host sync (round 21), while krun does one host fsync per FLUSH. Correction from round 22: that does not explain the gap.
krun without the host sync was not faster; the time goes into the path of each request between VM and Mac.

HTTP (p50 ms; parallel16 in req/s):

| Path | krun | Docker VMM | VZ |
|---|---|---|---|
| host → static, keep-alive / close | **0.248 / 0.425** | 0.525 / 0.700 | 0.246 / 0.425 |
| host → PHP, keep-alive / close | **0.536 / 0.598** | 0.782 / 0.807 | 0.670 / 0.723 |
| host parallel16 static / PHP | 15272 / **1491** | 16831 / 1076 | 15455 / 1306 |
| container → container static / PHP keep-alive | **0.062 / 0.157** | 0.103 / 0.250 | 0.064 / 0.284 |

Idle CPU (3 × 60 s in minutes 7–10 of an idle phase after the read set, VM without containers; % of one core):

| | krun | Docker VMM | VZ |
|---|---|---|---|
| host, VM processes | 1.28 / 1.36 / 1.30 | 10.6 / 13.6 / 13.9 | **1.00 / 1.08 / 1.13** |
| guest, all processes | 0.37–0.52 | 5.18–6.48 | 0.47–0.60 |

The memory block (round14-mem.sh) gave the same picture (krun 1.27–1.36 %, Docker VMM 13.8–14.1 % with one window
missing the VM process, VZ 1.07–1.12 %).

### Lando (bench/lando-bench.sh, s, medians of 3)

| Test | krun | Docker VMM | VZ |
|---|---|---|---|
| lando_start | **4.48** | 5.62 | 4.81 |
| typo3_cache_flush | **2.67** | 3.12 | 4.05 |
| fe_first_after_flush | **0.241** | 0.317 | 0.519 |
| fe_warm (median 10) | **0.043** | 0.046 | 0.057 |
| be (median 10) | **0.042** | 0.050 | 0.056 |
| symfony_cache_clear | **4.56** | 5.12 | 6.04 |
| api_first_after_clear | **0.243** | 0.281 | 0.574 |
| api_warm (median 20) | 0.069 | **0.044** | 0.120 |
| composer_dump_autoload_cms | **2.67** | 3.39 | 5.09 |
| typo3_list | **0.85** | 0.97 | 1.01 |

The app answers its pages with HTTP 500 on all engines, as in rounds 10 and 14.

### Efficiency cores (bench/round14-ecore.sh)

The round 14 method: VM processes under `taskpolicy -b`, lat, micro, read (bench-fs.sh) and the write set, three runs
alone, then one run under six busy Python loops, each loaded step capped at 3× its unloaded median or 20 min.

Alone (medians of 3; µs for lat, otherwise s):

| Test | krun | Docker VMM | VZ |
|---|---|---|---|
| getattr / lookup_missing / open_close p50 (µs) | **6.1 / 0.6 / 4.8** | 11.0 / 16.7 / 75.7 | 55.7 / 61.3 / 242 |
| open_read_bind_20k | **0.26** | 3.76 | 12.8 |
| http_static_x50 | 17.9 | **11.6** | 42.6 |
| find_cold | **15.2** | 34.0 | 106 |
| find_warm | **2.2** | 26.1 | 83.4 |
| grep_warm | **4.8** | 17.4 | 26.8 |
| tar_extract_22k | 181 | **117** | 252 |
| cache warmup / rewarm | 44.2 / 45.7 | **33.8 / 33.6** | 54.2 / 56.8 |
| npm_extract_33k | 179 | **65.9** | 260 |
| rm_rf_all | 64.8 | **63.0** | 72.2 |
| step times lat / micro / fs / write | 3.2 / 20.5 / 28.1 / 519 | 12.9 / 18.4 / 109 / 320 | 31.3 / 60.5 / 391 / 702 |

Under host load (one run per engine, results/round18/ecore-steps.csv):

| Step | krun | Docker VMM | VZ |
|---|---|---|---|
| lat | aborted after 13 s (cap 10 s) | **39.0 s** | aborted after 98 s |
| micro | 61.6 s | **38.9 s** | aborted after 185 s (open_read_bind_20k 109 s) |
| fs | **68.0 s** (find_cold 45.0, grep_warm 10.8) | 274 s (find_cold 59.5, grep_warm 72.9) | aborted after 1178 s |
| write set | aborted after 1207 s | aborted after 968 s | aborted after 1204 s |

Different from round 14, Docker VMM finished three of four loaded steps and krun two (round 14: krun one, Docker VMM
none); no engine finished the write set. On the efficiency cores Docker VMM's write set is now faster than krun's
(tar 117 vs 181 s, npm 66 vs 179 s; round 14 had both near 180 s); the first of its three write runs took 533 s,
the other two 308–320 s. VZ is the slowest engine on the E-cores in every metadata row.

Caveat: the Docker VMM write rows looked suspect (first run like round 14, the next two 2–3× faster) and were
re-measured in round 23 with the pin re-applied before every step and checked per thread during it. Docker VMM's
fast runs hold up (tar 123 s, npm 71 s, median of 3), its 533 s first run was the outlier; krun also came out
faster than here (tar 142 s, npm 73 s), so on the E-cores both engines are now within 15 % of each other. See
[Round 23](#round-23-e-core-write-set-with-a-verified-pin-2026-12-17-battery-07010749).

### Memory (bench/round14-mem.sh; MiB)

| Step | krun: krunkit RSS / footprint | Docker VMM: sailor RSS / footprint | VZ: VM process RSS / footprint |
|---|---|---|---|
| after boot (+30 s) | 1745 / 596 | 1629 / 111 | 1675 / 1074 |
| after read set | 2892 / 1002 | 2522 / 393 | 2824 / 1896 |
| 10 min idle | 2860 / 1013 | **1363 / 75** | 2826 / 1896 |

Guest after 10 min idle (used / page cache): krun 511 / 801, Docker VMM 381 / 370, VZ 449 / 745. Host-wide memory in
use (active + wired + compressor) is not usable this round: the no-engine baselines before the three runs were
15274, 12205 and 13605 MiB, a spread larger than the effect (krun ended 1180 MiB *below* its baseline). VZ keeps
its guest memory (footprint 1.9 GiB after the read set and after 10 idle minutes; the Ubuntu guest has no trim
timer); krun keeps about 1 GiB as in round 14; Docker VMM gives its guest memory back.

Correction (round 21): the sailor footprint column is not comparable. `footprint`'s headline misses guest pages
mapped only in Hypervisor.framework's stage-2 tables, which is nearly all of sailor's guest RAM (the krun and VZ
headlines undercount too, less). Docker VMM gives back free guest memory, not its page cache. Best comparable
estimate at 10 min idle: Docker VMM ~0.9 GiB, krun 1.9–2.9 GiB (krun's ledger may count part twice), not 1 GiB vs
75 MiB; to be re-measured with `phys_footprint` for both engines.

### Start times (bench/round14-start.sh and the starts of the other blocks; s)

| | krun | Docker VMM | VZ |
|---|---|---|---|
| VM start until `docker info` answers | 6.42–7.76, median 6.83 (8 starts) | **2.16–4.05, median 2.23** (5) | 8.21–9.35, median 8.61 (7) |
| `docker run --rm alpine true`, median of 10 (4 sets) | **0.136–0.144** | 0.223–0.228 | 0.169–0.175 |

The first VZ start after creating the profile took 18.2 s (not counted).

### Lando proxy on 80/443 (bench/round14-proxy.sh krun and vz)

Docker Desktop quit, Lando's normal proxy ports. On both krun and VZ the proxy ports 80/443 are forwarded by Lima's
host agent (`limactl` listening on `*:80` and `*:443`) and the app host resolves to 127.0.0.1; the script's
requests right after `lando start` got Traefik's 404 on both, exactly as in round 14 (routes not there yet).
VZ behaves like krun here; nothing VZ-specific was skipped.

### Notes and incidents

- The first `lando start` against an engine where the app has no containers removes Lando's build lock
  (`~/.lando/cache/<app>.build.lock`, a hash of the app config, not engine-specific). Every later start on any
  engine then reruns the build steps; `composer install` needs a proxy that only runs under Docker Desktop, so
  `lando start` failed on krun (P block Lando part empty) and each start appended the Apache `Alias` lines once
  more. Fixed by one successful `lando start` on Docker VMM (writes the lock again) and by removing the
  appended `Alias` lines in the bench Apache containers; krun's Lando part was rerun alone
  (`round18-lando.sh krun`, fresh VM). The Lando setup on VZ also needed the external volume `socket_dir`.
- The first `vmm-bench` image built in Docker Desktop had 0-byte binaries (find, tar, fio, coreutils:
  `exec format error`); the scripts send stderr to /dev/null, so that Docker VMM P block produced impossible
  numbers (find_cold 0.24 s, no fio rows). Rebuilt with `--no-cache`, the block was rerun; the discarded rows are in
  `results/round18/raw/aborted-vmm-p*.txt`. The images in krun and VZ were checked.
- `round14-ecore.sh` does not start an engine, it expects it running; in the overnight order (after the proxy block
  on VZ) krun was stopped and the krun E-core block recorded only errors in 31 s. krun and Docker VMM E-core blocks
  were rerun with the engine started first; discarded rows in `raw/aborted-ecore-krun-vmm.txt`.
- Changes to shared scripts (defaults unchanged for krun/vmm): `round14-*.sh` source `${R14_LIB:-round14-lib.sh}`;
  `round14-lib.sh` has `eng_up`/`eng_down`/`all_down`/`eng_pid`/`guest_free`; `round14-start.sh` takes
  `R14_ENGINES`, `round14-proxy.sh` an engine; `idle2.sh`, `round9-read.sh` and `round9-write.sh` know `vz`.

After the round: krun stopped, Docker Desktop quit, context desktop-linux, the vz profile, its `COLIMA_HOME` and the
`colima-vz` context deleted, the test images pulled into Docker Desktop removed by name, Lando proxy files identical
to the backup, no krunkit/limactl/VZ process left.

## Round 19: block writes (2026-12-16, AC power, Mac idle, 05:00–06:10)

Goal: close the gap to Docker VMM on named-volume fsync writes (round 18: krun 13.8k fio IOPS, Docker VMM 34k).
Three ideas, each A/B against the installed lib (libkrun `lab/round17-pwritev` 8789ee55, wrapper defaults
`KRUN_BLK_POLL_US=50`, `KRUN_BLK_WRITE_RA_KB=256`, halt polling 0). Scripts `bench/round19-host.sh`,
`bench/round19-syncbench.c`, `bench/round19-blk.sh inline|halt|crash`; data `results/round19/host.csv`,
`inline.csv`, `halt.csv`, `blk-crash.csv`. All VM rows: fresh boot per variant and run, variants interleaved,
medians of 3 [runs]. The baseline today is higher than in round 18 (fio volume ~16.2k IOPS instead of 13.8k on the
same lib): quiet Mac on AC instead of a working day.

### (a) fsync vs fdatasync on the host (`round19-host.sh 5`, 5000 x 4 KiB pwrite + sync, 5 runs, µs, median of runs)

| file next to the data disk image | pwrite+fsync p50 / p99 | pwrite+fdatasync p50 / p99 | sync alone, fsync vs fdatasync p50 / p99 |
|---|---|---|---|
| 64 MiB, written and cached (the data disk's steady state) | 18.7 / 27.3 | 18.5 / 22.2 | 16.6 / 22.9 vs 16.5 / 19.5 |
| 1 GiB sparse, every write fills a hole | 51.5 / 202.7 | 48.9 / 141.9 | 46.8 / 162.1 vs 44.6 / 75.6 |

Without a sync, a pwrite takes 1.8 µs. On an allocated file fdatasync is no cheaper at the median (-0.1 µs) and
trims only the tail. It only pays off when blocks are being allocated, and there it most likely skips metadata
that fsync commits. macOS does not document fdatasync: there is no man page and the SDK headers do not declare it
(the syscall is `SYS_fdatasync`). In xnu (`bsd/vfs/vfs_syscalls.c`) `fsync` calls `VNOP_FSYNC(MNT_WAIT)` and
`fdatasync` calls `VNOP_FSYNC(MNT_DWAIT)`, which promises only "file data retrievable", without timestamps. Neither
asks the drive to flush its cache (that is `F_FULLFSYNC`, unchanged). Whether APFS keeps allocation and extent
metadata under `MNT_DWAIT` is closed source and cannot be checked. Verdict: drop. There is no gain in the case that
matters, and the only gain is in the case whose durability cannot be verified. Not tried in the worker.

### (b) vCPU halt polling (`round19-blk.sh halt 3`, installed lib, `KRUN_HALT_POLL_US` 0 / 20 / 50)

| | 0 (in-kernel GIC) | 20 (userspace GIC) | 50 (userspace GIC) |
|---|---|---|---|
| idle, host CPU (60 s, % of a core) | **1.32** [1.32 1.30 1.45] | 1.77 [1.77 1.83 1.72] | 2.07 [2.12 2.07 2.03] |
| idle, guest CPU | 0.48 | 0.47 | 0.43 |
| fio volume IOPS | 16252 [16109 16512 16252] | 15235 [15235 15028 15538] | **17204** [17204 17540 17098] |
| fio volume fsync p50 / p99 µs | 48.9 / 169 | 52.5 / 185 | **45.3** / 171 |
| fio bind fsync p50 / p99 µs | 28.0 / 39.7 | 31.9 / 52.5 | 26.2 / 45.3 |
| MariaDB 20,000 single INSERTs flush=1 s | 1.64 [1.66 1.63 1.64] | 1.80 [1.84 1.80 1.76] | **1.61** [1.62 1.58 1.61] |
| MariaDB single INSERTs flush=2 s | 0.50 | 0.47 | 0.47 |

Any value above 0 also switches to the userspace GICv3, because HVF puts a vCPU that waits on the in-kernel GIC
to sleep without a WFI exit. At 20 µs the poll mostly misses the completion interrupt, so only the slower GIC
remains, and every write row is worse. At 50 µs the fio volume IOPS rise by 6 % and fsync p50 drops by 3.6 µs, and
MariaDB flush=1 is 2 % faster. The cost is idle host CPU +57 % (+0.75 points of a core). The weak-Mac round
measured worse: halt polling made krun's request latency over 100x worse once the E-cores were oversubscribed,
because a spinning vCPU takes the core that the device worker needs. Verdict: drop (keep 0). The gain is a fraction
of the gap to Docker VMM, and it costs battery and E-core behaviour.

### (c) virtio-blk requests served on the vCPU thread (`round19-blk.sh inline 3`, test lib, `KRUN_BLK_INLINE=1`)

libkrun patch on `lab/round17-pwritev` (not committed; kept locally as `results/round19/raw/inline.patch`): the block device registers
a queue-notify fast-write handler, like the virtio-fs inline path. The worker state sits behind a mutex. On a
notify, the vCPU thread `try_lock`s it and serves the ring the way the worker does: notifications disabled, in
order, used ring and interrupt per request, then re-enabled and rechecked. It serves at most `KRUN_BLK_INLINE_MAX`
requests (16). When the lock is taken (the worker is busy or in its poll window), when the budget runs out, or when
the ring holds a bad head, the notify falls through to the eventfd and the worker. That gives one owner at a time,
and reset waits for inline callers through an RwLock. Four unit tests (in-order completion of write, write, FLUSH
with data on disk; busy/other/inactive queue left to the worker; budget; bad head) plus the 124 existing ones pass
(`cargo test -p krun-devices --lib --features blk`). A = installed lib, I = test lib with inline on. Mixed load: 5 x
(drop caches, `find | xargs cat` of 20k files) plus `tools/lat` on a bind mount, alone, then while fio runs on a
volume.

| | A (worker, poll 50 µs) | I (inline) |
|---|---|---|
| fio volume IOPS | **16205** [16617 15504 16205] | 14946 [14951 14946 14866] |
| fio volume fsync p50 / p99 µs | **48.9** / 175 | 54.5 / 177 |
| MariaDB single INSERTs flush=1 / flush=2 s | **1.66** / 0.52 | 1.75 / 0.52 |
| bind mount find+cat 20k files, alone / during fio s | 1.15 / 1.07 | 1.11 / 1.05 |
| lat open_close p99 during fio µs | 3.5 [3.3 14.2 3.5] | 2.8 [3.4 2.8 2.7] |
| fio during the mixed load: IOPS / fsync p99 µs | 14064 / 189 | 14361 / 179 |

Inline is consistently slower on the volume: fsync p50 is +5.6 µs in all three runs, MariaDB flush=1 +5 %. The
round 16 poll window already removes the worker wakeups inside a burst. In that window the guest submits without
notifying at all, while the inline path needs a notify, so an MMIO exit, for every request. That exit costs more
than the worker wakeup it replaces. The mixed load shows no vCPU stall (the bind mount test is unchanged), but that
does not rescue it. Crash test (`round19-blk.sh crash`, inline variant, krunkit killed with SIGKILL during 4 dd
writers with fsync): 10/10 runs without a missing acknowledged record (0 of 20 630 missing, 0–4 unacknowledged ones
also present). Verdict: drop. It is slower, and it puts a mutex in the worker and a fsync on vCPU
threads.

### Where the time goes now

Per fio operation (write + fsync), the guest issues about 1.1 FLUSH, so one host fsync of 17–27 µs. Over the host
floor (pwrite+fsync 18.5 µs), 16.2k IOPS (62 µs per operation) still leave ~30 µs per fsync. Most of that is the
completion interrupt waking a sleeping vCPU (halt polling at 50 µs recovers only ~4 µs of it, because it needs the
slower GIC) and the guest's own ext4/jbd2 path. Docker VMM's 21 µs guest fsync is below one host fsync per flush.
None of the three ideas closes that gap. A remaining lever would be the interrupt path with the in-kernel GIC (not
reachable from userspace on HVF) or a cheaper flush primitive whose durability can be proven.

After the round: lab profile `krun` stopped, no krunkit/limactl left, context desktop-linux, libkrun checkout back on
`lab/round16`, `lib/libkrun.1.dylib` and the bundle unchanged, nothing committed or pushed. Each SIGKILL in the crash
test leaves one `limactl usernet` behind (ten here). They were killed by start time.

## Round 20: bind mounts

Question: how far are create/delete-heavy workloads on a virtio-fs bind mount from native macOS, and do longer guest
entry/attr timeouts (or the FUSE writeback cache) close part of it. Lab profile `krun` with the install bundle
settings (lab lib, notify agent, 4 queues, attr/entry 60 s, `cache=always`; `bench/round20-lib.sh`), one fresh boot
per configuration and run, A/B values interleaved (`bench/round20-ab.sh`). Results in results/round20
(`summary.csv`: medians; `native.csv`, `ab.csv`, `final.csv`: runs; `ops.csv`, `ops-summary.csv`: FUSE requests).

**The round 18 workload is not the same on both sides.** tree.tar holds 26,752 AppleDouble (`._*`) entries next to
its 22,065 files. GNU tar in the container writes them as files (48,817 files), macOS bsdtar folds them into xattrs
and by default restores Mac metadata per file, which alone triples its time (8.90 s, against
2.58 s with `--no-mac-metadata`). `bench/round20-write.sh` therefore measures the same file set everywhere:
`tar_noad` (tree.tar without `._*`), `npm_extract_33k`, `rm_rf_noad`, then the round 18 sequence in containers only.

| s, median of 3 | native APFS | bind mount (krun) | bind / native | named volume (ext4) |
|---|---|---|---|---|
| tar_noad (22k files, 4.7k dirs) | 2.58 | 4.82 | 1.87 | 0.87 |
| npm_extract_33k | 3.14 | 5.12 | 1.63 | 0.68 |
| rm_rf_noad (55k files) | 4.12 | 6.54 | 1.59 | 0.52 |
| round 18 sequence: tar_extract_22k / npm / rm_rf_all | – | 8.49 / 5.04 / 8.81 | – | 1.15 / 0.65 / 0.65 |

The bind mount is 1.6–1.9 x native; the guest's ext4 is 3–8 x faster than native APFS.

### FUSE requests per workload (`bench/round20-trace.sh`, ftrace hist on fuse_request_send/end)

| traced run | requests | per file | main requests (count x mean guest round trip) |
|---|---|---|---|
| tar_noad | 314k | 14 | CREATE 22k x 57 µs, SETATTR 80k x 13, GETATTR 46k x 6, GETXATTR 44k x 6, WRITE 43k x 8, LOOKUP 30k x 8, RELEASE 22k x 16 |
| npm_extract_33k | 436k | 13 | CREATE 33k x 52, SETATTR 100k x 14, GETATTR 68k x 7, GETXATTR 67k x 6, LOOKUP 55k x 8 |
| rm_rf_noad | 143k | 2.6 | UNLINK 55k x 69, RMDIR 11k x 87, READDIRPLUS 22k x 37, GETATTR 56k x 7 |
| Homebrew libkrun 1.19.8, tar_extract_22k (17.2 s) | 1,150k | 24 | GETATTR 612k |

Per extracted file GNU tar costs CREATE, ~3.6 SETATTR (fchown, fchmod, utimensat), two GETXATTR of
`security.capability` (the VFS kill-priv check on chown and on the first write; the FUSE inodes never get `S_NOSEC`), two
GETATTR (`fuse_permission` and `may_o_create` after the guest's own changes invalidated the attributes), a LOOKUP,
WRITE, FLUSH and RELEASE. CREATE, UNLINK and RMDIR are dominated by the host APFS call, which native pays too. The gap
is the fixed cost of ~5–8 µs per request on the ~10 requests per file that native handles as cheap syscalls. None of
these requests depends on a cache timeout.

### Longer entry/attr timeouts (`KRUN_FS_ATTR_TIMEOUT_MS` = `KRUN_FS_ENTRY_TIMEOUT_MS`)

| median of 3 boots | 1 s | 60 s (bundle) | 3600 s |
|---|---|---|---|
| tar_noad / npm / rm_rf_noad s | 4.84 / 5.19 / 6.93 | 4.82 / 5.12 / 6.54 | 4.85 / 5.08 / 6.88 |
| tar_extract_22k / rm_rf_all s | 8.76 / 9.21 | 8.49 / 8.81 | 8.41 / 8.71 |
| find_cold / find_warm / grep_warm s | 2.75 / 1.45 / 0.90 | 2.78 / 0.46 / 0.87 | 2.74 / 0.47 / 0.86 |
| php_like_stat_10k s | 0.27 | 0.22 | 0.22 |
| 10k stat in one container: warm / after 70 s idle ms | 15 / 115 | 15 / 114 | 15 / 38 |
| host change seen in container, ms (edit, editor save, create, delete, rename, new dir; git checkout of 220 files) | 73–82; 112 | 72–86; 111 | 73–83; 114 |
| same, container reads only by path with cached and negative entries (2 boots) | – | 50–59; 91–93 | 50–61; 93–95 |
| edit of a cached file while the guest notify agent is stopped | – | stale 58.8 s | stale > 90 s (up to 1 h) |
| ... after the agent restarts | – | 0.27 s | 0.31 s |

(`bench/round20-notify.sh`: a running container polls every 20 ms for host changes in a git work tree; agent stop
only in round 1.) Create/delete workloads do not move: the difference between the timeouts is inside run noise
(rm_rf at 1 s +5 %). With notify, the visibility of host changes does not depend on the timeout. The only gain of
3600 s over 60 s is a stat pass after more than 60 s of idle (114 → 38 ms per 10k files). The cost: the timeout is
the only safety net when notifications stop (agent crashed or stopped, DKMS module missing after a kernel update).
Then a file the guest has cached stays stale for up to an hour instead of up to a minute. Verdict: drop; keep 60 s.

### FUSE writeback cache (`KRUN_FS_WRITEBACK=1`, 60 s timeouts, 2 runs; `bench/round20-wb.sh`)

tar_noad 5.28 s (+10 %), npm 5.81 s (+13 %), rm_rf_noad 7.31 s (+12 %), round 18 sequence 9.80 / 6.21 / 9.72 s. All
are slower. A host reader saw a file the container wrote and closed, an append through a held fd (after 1 s) and the
mtime the same way as without writeback (an mmap store without msync stays invisible after 3 s in both
configurations). Notify latencies are unchanged. But host edits of files the guest wrote get lost on the guest side:
after the extraction the host appended a line to 100 extracted files, and a new container saw 99 of them without
the line (0 of 100 without writeback). With writeback the guest kernel trusts its own size and mtime over the
server's, so an editor or a `git checkout` on the host that changes a file the container created shows up
truncated or old in the container. Verdict: drop, as in round 8.

### What could still close the gap (not built)

- Fewer requests per file. The two `security.capability` GETXATTRs (~0.3–0.6 s per extraction, 6–7 %) and the two
  GETATTRs after the guest's own SETATTR/CREATE come from the stock guest fuse module. Removing them needs a kernel
  change, for example `SB_NOSEC`-style trust or a cached negative xattr. Later; it is outside the DKMS transport
  module.
- Cheaper round trips. ~6 µs for a GETATTR is mostly virtqueue and interrupt cost, the same floor as in rounds 16–19.

Nothing was adopted: no libkrun branch, no provision or bundle change. After the round: lab profile `krun` stopped,
no krunkit/limactl left, context desktop-linux, libkrun checkout on `lab/round16`, nothing committed or pushed.

## Round 20b: usernet leftover (2026-12-16)

Cause: after a SIGKILL of krunkit or of the host agent nobody runs `limactl stop`, so the `limactl usernet` process
(gvproxy for `user-v2`) keeps running; Colima clears `_networks` before the next start when no instance runs (and an
uninstall deletes the Lima home), so the PID file is gone, Lima starts a second usernet and the old one plus the ssh mux
connected through it stay forever, one per crash; nothing fails, they just pile up. Fix: Lima `lab/round16` `02917af4`
("limactl usernet: exit once the PID file no longer names this process", +23 lines and a unit test), which polls the PID
file every 5 s; upstream has no fix. With bundle `krun-lab-20261216` on a throw-away profile: SIGKILL krunkit or the
host agent, then stop/start, leaves exactly one usernet and one mux; three normal stop/start cycles and a crash followed
by `uninstall.sh` leave no process behind.

## Round 21: Docker VMM block writes and memory (2026-12-16, AC power, 07:27–08:00)

Why Docker VMM wins on named-volume fsync writes (round 18: 34k fio IOPS vs krun 14–16k, MariaDB single INSERTs
flush=1 1.08 vs 1.66 s), and what its 75 MiB idle footprint means. Docker Desktop 4.102 (engine 29.10.1, kernel
7.0.14-linuxkit, 11 vCPU / 8 GiB). Guest inspected from a privileged container (`nsenter -t 1`), host side with `ps`,
`lsof`, `footprint`, `vmmap`, `sample` and `otool -tV` of `libsailor.dylib` (no root). The lab VM was started for
daily use during the round and did a volume migration, so the memory part ran next to a busy krunkit; the fio block
ran before. Data in results/round21 (`guest-config.csv`, `fio-vmm.csv`, `mem.csv`), raw logs and disassembly excerpts
in results/round21/raw.

### Block writes: Docker VMM does not sync on a guest FLUSH

The guest asks for flushes like ours: virtio-blk with `write_cache` = write back, `fua` 0, ext4 with `barrier`,
`commit=5`, `data=ordered` (plus `discard,noauto_da_alloc`). The differences in the guest are minor (scheduler `none`
with 11 hardware queues vs our `mq-deadline` with 1). The difference is on the host: `com.docker.sailor` serves
`Docker.raw` (raw sparse 128 GiB, opened O_RDWR without O_SYNC/O_DSYNC) through `virtio_blk::backend_raw::RawFileBackend`,
whose `flush` is two instructions, `mov x0, #0; ret`: FLUSH completes with no syscall. `F_FULLFSYNC` on the image
happens only in `flush_on_shutdown`; the qcow2 and VHDX backends do call `F_FULLFSYNC` on flush, and virtiofs
`fsync` uses `F_BARRIERFSYNC`, so only the raw named-volume path skips it. A `sample` of sailor during fio
`--fsync=1` shows the blk worker in `pwrite` and no fsync/fcntl frame.

fio in Docker VMM (same job as round 7/16, 4 KiB randwrite on a fresh named volume, 15 s, 3 runs, Mac idle):

| | IOPS | fsync p50 / p99 µs |
|---|---|---|
| buffered, fsync=1 | 24.5k–36.3k | 20–32 / 129–153 |
| O_DIRECT, no fsync | 54–55k (write 16–18 µs) | – |
| O_DIRECT, fsync=1 | 26–31k | **12.5–13.6** / 107–132 |

With O_DIRECT, the fsync is a FLUSH round trip and takes 13 µs in the guest, less than the host's own
pwrite + fsync floor (18.5 µs, round 16) and less than a bare host fsync (17 µs). A real host fsync per FLUSH cannot
fit, which matches the disassembly. Most of our gap (round 19: ~1.1 FLUSH per fio op, one host fsync of 17–27 µs each) is
that fsync. Docker VMM's acknowledged writes sit in the macOS page cache: they survive a crash of the VM or of
Docker Desktop, not a macOS panic or power loss before writeback; for MariaDB with flush=1 that is roughly
`innodb_flush_log_at_trx_commit=2`. Nothing to copy: the only lever is dropping the fsync, which we don't do. The
guest scheduler (`none`) is untested and worth at most a few µs.

### Memory: the 75 MiB is a counting artefact

`footprint`'s headline "Footprint" (what `mem_snap` and rounds 12–18 recorded) only counts pages mapped in the
process's own page tables. Guest pages touched only by the vCPUs live in the Hypervisor.framework stage-2 mapping
and are missing; the `phys_footprint` ledger (in `footprint`'s "Auxiliary data", the MEM column of `top` and
Activity Monitor) includes them. Docker VMM's guest RAM is a separate shared mapping that sailor rarely touches, so
its headline stays tiny:

| sailor (Docker VMM), MiB | RSS | headline footprint | phys_footprint | guest used / cache / free |
|---|---|---|---|---|
| guest cache full (07:41) | 5642 | **124** | **7915** | 480 / 7108 / 345 |
| after the read set | 7040 | 852 | 7885 | 554 / 4805 / 2575 |
| 1 min later | 3637 | 740 | 3739 | 524 / 2255 / 5154 |
| 10 min idle | 3635 | 740 | 3729 | 528 / 2256 / 5150 |

Docker VMM does give freed guest memory back, within a minute and per 16 KiB: the guest reports free pages at
`page_reporting_order=2` (16 KiB, one host page) after 500 ms (a Docker kernel parameter), and sailor's
`Vm::release_range` does `hv_vm_unmap` + `madvise(MADV_FREE)` + `hv_vm_map` per range. Host-wide memory in use fell
by 3.1 GiB with the 4.1 GiB drop of its ledger. It does not trim the page cache: no reclaim agent in the guest
(`drop_pagecache` 0, `pgsteal_proactive` 0; the cache shrank by kswapd while memory was full) and the cache stayed
flat over 10 idle minutes. So Docker VMM's idle cost is guest used + page cache + a few hundred MiB, not 75 MiB.

The krun numbers in rounds 12–18 are the same headline and undercount too, but less, because libkrun's devices touch
guest pages through the process mapping. On the other side krunkit's ledger can exceed its guest: the daily VM
(8 GiB, during a volume migration) showed headline 6492, `phys_footprint` 13.6 GiB, RSS 11 GiB. That matches
headline + `--vmObjectDirty` (6492 + 7451), as if pages mapped both by the process and in stage 2 count twice; not
verifiable without root (`footprint --unmapped`). Best comparable from round 18 (10 min idle, guest
used + cache: krun 1.3 GiB, Docker VMM 0.75 GiB): RSS krunkit 2.86 GiB vs sailor 1.36 GiB, of which 0.45 GiB is the
clean mapping of the read-only `desktop.img`. Docker VMM uses about a third to a half of krun's memory at idle,
not a fourteenth. For future
rounds record `phys_footprint`, headline and host-wide delta for both engines.

Copyable without touching durability: report free pages at 16 KiB (`page_reporting.page_reporting_order=2` on the
guest cmdline, or at runtime in `/sys/module/page_reporting/parameters/`) and release reported ranges in libkrun with
`hv_vm_unmap` + `MADV_FREE` + `hv_vm_map` at 16 KiB instead of replacing whole 2 MiB blocks. Docker shows this works
on macOS; the cost is a fragmented stage-2 mapping (sailor holds ~2060 guest RAM regions), to be measured.

Corrections: round 18's table ("10 min idle 1363 / 75") and the deck (slide "Speicher im Leerlauf": "rund 1 GiB
statt 75 MiB", and its note "Docker VMM (sailor) 75 MiB") compare krun's headline with a sailor headline that misses
the guest RAM. Round 14's host-wide +114 MiB at 10 min idle lies below the guest's own used + cache (~0.8 GiB) and
inside its ±0.4 GiB noise, so it does not show a near-zero cost either. Correct statement: both give free guest
memory back (Docker VMM faster and at 16 KiB); at 10 min idle Docker VMM holds about 0.9 GiB (RSS minus image
mapping), krun 1.9–2.9 GiB (RSS 2.86 GiB, of which up to the 1.0 GiB headline may count twice), not 1 GiB vs
75 MiB.

After the round: Docker Desktop left running (the lab VM's volume migration reads from it), context `desktop-linux`,
the fio container and volume removed by name, `alpine` (pulled for this round) removed, `.vm-busy` removed, nothing
committed.

## Round 22: flush without host sync (2026-12-16, 08:09–09:30, AC power, user starting his work day)

Idea (round 21): Docker VMM acknowledges a guest virtio-blk FLUSH without any host sync. Do the same in krun to close
the named-volume fsync gap (round 18: krun 14–16k fio IOPS vs Docker VMM 34k). Accepted trade-off: flushed data is
in the macOS page cache, so it survives a VM crash but not a macOS panic or power loss.

libkrun `lab/round22-noflush` `2416a2e3` (on `lab/round17-pwritev`), +46/-3 lines including a unit test:
`KRUN_BLK_FLUSH=sync|none`, where unset means `sync`, which keeps the old behaviour. With `none`, a FLUSH completes
after the format driver's flush (a no-op for raw) without `fsync`. `VIRTIO_BLK_F_FLUSH` stays advertised, so the
guest keeps its write ordering. With `none`, each writeback disk is synced once when the VMM exits cleanly (guest
power-off). This runs through a `VmmExitObserver` because `Vmm::stop` calls `_exit`, so `DiskProperties::drop` never
runs. krunkit.log then shows `<disk>: synced disk on exit` at info level. Note: imago's `sync()` on macOS is plain
`fsync(2)`, not `F_FULLFSYNC`, so even `sync` never flushed the drive cache.

Method: a throw-away profile `krtest` (4 vCPU, 4 GiB) installed from the bundle. Each variant got a fresh boot
through `krun-colima stop/start`, with `KRUN_BLK_FLUSH` in the start environment (checked in the krunkit environment
with `ps -E`). Script: `bench/round22-blk.sh ab|crash|stop`. Data: `results/round22/blk.csv`, `diag.csv` and
`crash.csv`, raw logs in `results/round22/raw`. The Mac slept from 08:33 to 09:13 during one diagnostic block, so
that block was discarded and repeated. All the other blocks ran without sleep, on AC power.

| 6 interleaved pairs (3 sync first, 3 none first), median [range] | sync | none |
|---|---|---|
| fio 4k randwrite fsync=1, named volume, 30 s, IOPS | **18255** [16395–18986] | 16626 [16222–17269] |
| fio fsync p50 / p99 µs | **42.8** / 149.5 | 51.2 / **137.2** |
| MariaDB 20k single INSERTs flush=1 s | **1.53** [1.45–1.78] | 2.16 [2.08–2.28] |
| MariaDB 20k single INSERTs flush=2 s | **0.51** [0.50–0.52] | 0.90 [0.86–0.91] |

`none` does not close the gap: fio is 9 % slower in this block, and MariaDB is 40 % slower at flush=1 and 75 % slower
at flush=2. The diagnostics (`diag.csv`, 2 pairs each) narrow down where the time goes:

- In a second fio block with 15 s jobs, `none` came out ahead: buffered fsync=1 gave 16.9–17.0k vs 15.9–16.4k IOPS,
  and O_DIRECT fsync=1 gave 17.6–18.2k vs 9.7–15.4k. So fio moves by about ±10 % between blocks, either way.
- A 4 KiB O_DIRECT write with no flush takes 29.6 µs in both modes (33k IOPS), against 2 µs for a host `pwrite`
  (`round19-syncbench`, which stays at 2.1 µs over 15 M random writes to a 1 GiB file, even sparse, so it does not
  slow down while dirty data piles up). Per-request VM overhead, not the host sync, dominates the write path. Docker
  VMM's 34k fsync=1 IOPS means about 15 µs per request.
- MariaDB flush=2 issues only about 470 writes and 430 flushes in total, yet takes 0.90 s with `none` vs 0.51 s with
  `sync`. With the datadir on tmpfs (no block I/O at all) it takes 0.88–0.92 s in both modes. A guest CPU loop and
  fork are the same in both modes. So `none` is about as fast as no I/O at all, and the host `fsync` calls in `sync`
  make this ping-pong workload faster. The likely reason is host scheduling: the block worker's syscalls keep the
  krunkit threads on fast cores or at a higher clock. This was not proven (no CLPC/powermetrics trace).

Crash test (`round22-blk.sh crash 10`, `none`): 4 writers on a named volume each report a record only after dd's
`fsync`, and krunkit gets SIGKILL after 500–3500 reports. Over the 10 kills, all 23177 acknowledged
records were on the volume (0 missing). `e2fsck -fn` of the data disk with Docker stopped (after the journal replay
on boot) found no errors (exit 0, 10/10). Clean stop (`round22-blk.sh stop`): after a 64 MiB write and
`krun-colima stop` (4.8 s), krunkit.log shows `synced disk on exit` for all three disks.

Verdict: do not turn it on. The libkrun commit is pinned in the bundle and the lab `lib/` because its default (`sync`)
is the old behaviour (bundle `krun-lab-20261216.tar.gz` sha256 `b06e347d`, `lib/libkrun.1.dylib` `76e56acb`). The wrappers leave `KRUN_BLK_FLUSH` unset, so the knob is available but off. The named-volume
gap to Docker VMM sits in the per-request path (notification, completion interrupt, vCPU wake-up), not in the host
sync. A next step would be to trace one QD1 request in krun against Docker VMM.

## Round 23: E-core write set with a verified pin (2026-12-17, battery, 07:01–07:49)

Re-measures the round 14/18 E-core write set (round7-write.sh steps on the bind mount: tar 22k, PHP cache warmup
and rewarm 10k, npm 33k, rm -rf) because round 18's Docker VMM rows were suspect (see the caveat in round 18).
`bench/round23-ecore.sh krun|vmm <label> bg|p` runs one set on the running engine; in `bg` mode it re-applies
`taskpolicy -b` to all VM processes before every step and requires every thread at priority ≤ 4 in `ps -M`
(three tries, else the run is invalid), and a sampler re-applies the pin and logs threads above 4 every 2 s during
the step (`results/round23/pin.csv`: procs, threads, threads not in background before the step, tries, samples,
samples with an offender, most offenders in one sample). `bench/round23-all.sh` alternates the engines
(vmm, krun, krun, vmm, vmm, krun, then one unpinned P-core run each), `bench/round23-summary.py` writes
`results/round23/summary.csv`; runs in `write.csv`.

Setup: lab profile `krun` with the install bundle settings (`krun_up`, lib `76e56acb`, 11 vCPU / 8 GiB), Docker
Desktop 4.102 (engine 29.10.1, 11 CPU / 8 GiB), one engine at a time. MacBook on battery the whole round (98 → 89 %,
low power mode off), no sleep or wake in `pmset -g log`, Mac otherwise idle. Rounds 14 and 18 ran on AC.

| s, median (min–max) of 3 | krun, E-cores | Docker VMM, E-cores | krun, P-cores (1 run) | Docker VMM, P-cores (1 run) |
|---|---|---|---|---|
| tar_extract_22k | 142.4 (126.0–143.6) | **122.7** (113.4–126.4) | **8.39** | 9.56 |
| cache_warmup_10k | **32.2** (25.0–35.8) | 34.5 (31.5–39.1) | **2.27** | 2.49 |
| cache_rewarm_10k | **36.5** (29.1–40.2) | 39.6 (35.8–40.0) | **2.79** | 3.04 |
| npm_extract_33k | 72.7 (72.5–74.4) | **70.6** (70.1–80.8) | **4.97** | 5.81 |
| rm_rf_all | 81.3 (74.3–89.3) | **67.0** (63.3–71.8) | 10.18 | **8.86** |

Pin evidence: every pinned step started with all threads in background on the first try (Docker VMM 8–9
processes, 234–259 threads; krun 4 processes, 69 threads), except one Docker VMM step where `com.docker.sailor`'s
main thread was at 46 and the second try fixed it. During the steps at most 1–3 threads were above 4 in a sample,
in 0–4 of 12–74 samples per step, always a single sailor or krunkit thread, pinned again within 2 s. The pin did
not leak.

Result: Docker VMM's fast round 18 runs (tar 107–117 s, npm 62–66 s) are reproduced, the slow first run (533 s
write step) is not; the "escaped threads" explanation does not hold. krun is faster than in rounds 14/18 too
(tar 142 vs 180 s, npm 73 vs 179 s) while the P-core times are within 7 % of round 18, so something in the E-core conditions
changed for both engines (battery instead of AC, lib `76e56acb` instead of `1a686925`); this round cannot separate
the two. On the E-cores the engines are now within 15 % on every step, Docker VMM ahead on tar and rm -rf, krun on
the PHP cache steps. On the P-cores krun is 8–15 % faster except on rm -rf.

Discarded: Docker VMM's first run (tar 160.6 s, npm 70.2 s; `valid=0` in `write.csv`) failed a rule dropped
afterwards (offending threads in more than 5 % of the samples: sailor's main thread at 46 in 4 of 17 samples of the
cache warmup); the rule counted single kernel-boosted threads the pin cannot hold down, so the run was repeated.
Not done: the `once` control mode in `round23-ecore.sh` (round 18's pin-once method side by side).

### Idle memory (`bench/round23-mem.sh`, 2026-12-18/19, battery 99–100 %)

Each engine started fresh (8 GiB, 11 CPUs; krun with the daily profile's libkrun `lab/round25`), 60 s boot, then the
round 16 read set (`bench-fs.sh`) and a tar of the whole 1.5 GB corpus to fill the guest page cache, then 10 min idle.
MiB; host Δ = host memory in use (active + wired + compressor) minus the baseline with both engines down.

| | step | RSS | headline | `--vmObjectDirty` | `phys_footprint` | guest used / cache / free | host Δ |
|---|---|---|---|---|---|---|---|
| krun | boot | 1935 | 654 | 1280 | 1923 | 316 / 618 / 6977 | +1241 |
| krun | idle 0 | 5398 | 2255 | 3168 | 5358 | 388 / 2423 / 5099 | +206 |
| krun | idle 5 | 5407 | 2258 | 3200 | 5403 | 311 / 2427 / 5173 | +196 |
| krun | idle 10 | 3019 | 1075 | 1993 | **3012** | 352 / 812 / 6746 | −979 |
| Docker VMM | boot | 1624 | 76 | 1378 | 1223 | 406 / 632 / 6896 | +1734 |
| Docker VMM | idle 0 | 3725 | 408 | 3577 | 3330 | 389 / 1018 / 6527 | +2931 |
| Docker VMM | idle 5 | 2005 | 393 | 3581 | 1594 | 415 / 529 / 6989 | +1872 |
| Docker VMM | idle 10 | 2002 | 393 | 3582 | **1589** | 413 / 530 / 6992 | +1947 |

After 10 idle minutes krun's ledger is 3.0 GiB, Docker VMM's 1.6 GiB, with about the same guest content (used +
cache 1.16 vs 0.94 GiB). krun's `phys_footprint` again equals headline + `--vmObjectDirty` (1075 + 1993 = 3068),
the possible double count described above, so its real cost lies between 2.0 and 3.0 GiB. The difference in
timing: Docker VMM's guest gives the read cache back within 5 minutes (page reporting at 16 KiB), krun holds it until
`krun-mem-trim` runs, which waits for a 5-minute load average below 0.5 and so first fires between 5 and 10 min.
The host Δ column is noise at this scale (krun ends 1 GiB below its own baseline); the baseline moves with what the
rest of the Mac does in the 30 s before each run. Docker VMM's idle-0 sample matches the aborted run of this round
(`phys_footprint` 3330 vs 3414).

(Round 26 found that `phys_footprint` counts guest pages that krunkit wrote twice: krun's real values are the
`--vmObjectDirty` column, 2.0 GiB after 10 minutes; see "The base overhead" there.)

Result: at idle Docker VMM needs about 1.6 GiB, krun 2.0–3.0 GiB once the trim timer has run and up to 5.4 GiB
right after a cache-filling workload. Candidates, not done: 16 KiB free page reporting (the copyable part above) and
a shorter trim delay.

Invalid runs (rows kept locally, not committed): the first Docker VMM run found no `vmm-bench` image (removed after the E-core set);
the second ran its workload in 2 s without an error and left the cache empty; the cause
was not found, a manual run right after worked. `round23-mem.sh` now aborts when the tar returns no bytes.

## Round 26: free memory sooner (2026-12-19, battery 78–100 %)

Two changes, measured together against the released stack:

- libkrun `lab/round26`: the balloon gives back reported ranges of any whole host pages, not only whole 2 MiB
  blocks. Partial blocks are `madvise(MADV_FREE)`d while the range is out of the hypervisor mapping, as Docker
  VMM's sailor does (round 21); whole blocks are still replaced. The guest reports at `page_reporting_order=2`
  (16 KiB, one Mac page) instead of 9 (2 MiB), set by `provision.sh` through tmpfiles.
- `krun-mem-trim`: runs every minute instead of every 5, and reclaims once the 1-minute load average was below
  0.5 on two runs in a row, instead of the 5-minute load average once. A pause of a minute keeps the cache.

Same branch: the halt polling commits (round 8, off by default since) and `KRUN_BLK_FLUSH` (round 22, off) are
dropped, 47 own commits on `stable-1.19.x` instead of 50.

`bench/round26-mem.sh <bundle> <released dylib> A B B A` installs a bundle on a throw-away profile (4 CPUs, 8 GiB)
per run: A = libkrun and `provision.sh` of krun-lab-20261218-3, B = the new ones. Each run: 60 s boot, the round
16 read set and a tar of the corpus, 10 idle minutes sampled each minute (`phys_footprint` of krunkit, guest
`free -m`), then a churn step (512 MiB written to tmpfs and deleted, 3 times). `R26_LOAD=300 R26_IDLE_MIN=15`
adds 5 minutes of 4 busy vCPUs after the workload, as a test suite would. Results in `results/round26/`.

| run | boot | idle 0 | idle 10 | idle 15 | trimmed at |
|---|---|---|---|---|---|
| A 1 | 1685 | 5234 | 2349 | | 2 min |
| B 2 | 1632 | 5149 | 2128 | | 2 min |
| B 3 | 1636 | 5174 | 2181 | | 2 min |
| A 4 | 1694 | 5202 | 2371 | | 2 min |
| B with 5 min load | 1655 | 5190 | 2138 | 2132 | 4 min after the load |
| A with 5 min load | 1698 | 5226 | 5223 | 2439 | 15 min after the load |

MiB, `phys_footprint`. Guest content after the trim is the same in both (used about 480, cache 810–840).

Result: 16 KiB reporting saves about 200 MiB after the trim (2.13–2.18 vs 2.35–2.44 GiB). The timer is the larger
effect: after a busy phase A held 5.2 GiB for 15 minutes, B gave it back after 4. Without load both trim at 2
minutes, because the old 5-minute average was already low. No slowdown: read set, tar and churn time the same
(churn 2.6–3.0 s in both); one A tar took 34.6 s instead of 14–17 s (run with load, cause not found), and A's
cold `find` varied 2.1–6.4 s against B's 2.1–2.2 s.

### The base overhead: `phys_footprint` counts host-written guest pages twice

krun's boot footprint (1.63–1.70 GiB) looked about 0.7 GiB above what the guest uses (used + cache 0.92 GiB),
Docker VMM's about 0.2 GiB. On a throw-away VM (8 GiB, 4 CPUs, lab libkrun `lab/round26`), caches dropped and
memory compacted before each step, 2 GiB were written into guest memory once by the guest (`dd` to tmpfs) and once
by the host (`cat` of a 2 GiB file on the virtio-fs mount: krunkit `pread()`s into guest RAM through its own
mapping), twice each (`results/round26/double-count.csv`, MiB):

| step | headline | `--vmObjectDirty` | `phys_footprint` | Mac free | guest not free |
|---|---|---|---|---|---|
| base | 254–295 | 621–674 | 862–956 | 5358–5564 | 558–564 |
| guest wrote 2 GiB | +1 | +1979 / +2012 | **+1981 / +2013** | −2018 / −1863 | +2058 / +2037 |
| host wrote 2 GiB | +2035 / +2020 | +2028 / +2014 | **+4063 / +4034** | −1885 / −2034 | +2053 / +2059 |

A page that krunkit writes into guest memory counts once in the process's own mapping (headline) and once in the
VM object (`--vmObjectDirty`); `phys_footprint`, which Activity Monitor shows as "Memory", is their sum. The Mac's
free memory falls by 2 GiB either way. The double count ends when the guest frees the page. Every virtio-fs read
and every block read lands this way, so the guest page cache, the boot cache included, counts twice. krunkit's
real cost is `footprint --vmObjectDirty`.

The 0.7 GiB at boot are thus about 0.3 GiB of boot cache counted twice, 283 MiB that the guest kernel reserves
(`dmesg` "reserved": struct pages, kernel image; not in `free`'s "used", but touched guest memory), and about
70 MiB on the host side (`--vmObjectDirty` minus guest memory not free: libkrun, firmware, malloc). Nothing big to
win on the host side. Avoiding the double count would need another way for libkrun to write into guest memory
(XNU accounting, unclear outcome) and would change the number shown, not the memory used; not done.

Corrections to earlier rounds: round 23's krun idle rows (`phys_footprint` 5358 / 5403 / 3012) overstate krun by
the host-written cache; counted like Docker VMM (`--vmObjectDirty`, 3168 / 3200 / 1993) krun holds 2.0 GiB after
10 idle minutes against Docker VMM's 1.6 GiB, and 3.2 GiB right after the workload against 3.3 GiB. Docker VMM's
`--vmObjectDirty` is not comparable (it counts the clean mapping of `desktop.img`), its `phys_footprint` is. Round
26's rows are `phys_footprint` too: after the trim, about 0.3 GiB of each is the double-counted cache.

## Round 27: upstream virtio-fs fixes (2026-12-26, battery 98–91 %)

libkrun `lab/round27` = `lab/round26` plus five upstream macOS virtio-fs commits from `main`:

| Upstream | Change |
|---|---|
| 68b016e8 | list xattr names before reading the owner override |
| 7244f044 | refuse POSIX ACL xattrs |
| 75cbc4e3 | the read-only handles of an inode share one host file; lab addition: only while the host file still has a link, so a file the Mac removed or replaced gets its own descriptor |
| eb854670 | test only: O_SYNC and O_DIRECT opens share the host file (our OPEN/OPENDIR split already existed) |
| c65ef3e1 | guest appends land at the host's end of file (`O_APPEND` + `writev`), so lines the Mac appends at the same time are not overwritten |

Not taken: e3a887a2 and 736e5490 (the code they change does not exist in 1.19), 30747cb5 (clashes with our readdir
rework; fixes an overlayfs-on-virtio-fs case of podman).

Smoke test on a throw-away VM: Mac and guest append 1000 lines each to one file, 2000 intact lines; 64 parallel
`cat` of one file raise krunkit's descriptors by 1 (before: one per open); a host FIFO does not hang; xattrs set on
either side read back.

A/B with `bench/round27-ab.sh`: the release bundle on a throw-away profile (11 CPU / 8 GiB, full guest setup),
B swaps only the library; order A B B A A B, fresh boot each. Medians of 3 (`results/round27/ab.csv`):

| Test | A round26 | B round27 |
|---|---|---|
| find cold / warm | 2.38 / 0.43 s | 2.92 / 0.42 s |
| grep warm, stat 10k | 0.79 / 0.20 s | 0.79 / 0.20 s |
| tar, npm 33k, rm -rf | 4.31 / 4.94 / 6.89 s | 4.34 / 4.86 / 6.78 s |
| tar 22k, rm all | 8.40 / 8.87 s | 8.59 / 9.02 s |
| notify paths (edit … new dir) | 49–59 ms | 48–60 ms |
| open 10k PHP files 3x, 8 parallel | 0.47 s | 0.45 s |
| open one file 64x200 | 1.25 s | 1.24 s |
| append 4x5000 lines / 256 MB | 0.45 / 0.24 s | 0.45 / 0.25 s |
| intact lines after parallel append | 20000 | 20000 |

No difference beyond noise. find cold fell through the night (8.75, 3.23, 2.92, 2.38, 2.36, 2.39 s in run order:
the host cache filling after the install); the last A and B side by side: 2.36 and 2.39 s. In this run only the
guest appends, so both keep every line; the Mac-and-guest case is the smoke test above. Invalid: the git checkout
notify rows (commit signing failed in the test repository) and `krunkit_fds_after_open`, which counts all of
krunkit's descriptors, about 29000 of them held for inodes.

## Round 28: the in-app HTTP gap was a readdir cache that never completed (2026-12-27, battery 47–40 %)

The Mac was in light use (load average 2–4), so small differences count for nothing here. Test VM: a copy of the
installed release (libkrun `lab/round27`) as profile `ktest`, 11 CPU / 8 GiB. `bench/round28-http.sh` runs the app's
Apache and PHP-FPM without Lando, proxy and database and requests the static path of `http_static_x50`, which the app
answers with a Symfony 404.

**Cause.** A syscall trace of PHP-FPM showed 980 `getdents64` calls per request at 24 µs each (23.6 ms). Linux
completes the FUSE readdir cache of a directory only from the exact offset where an earlier reader stopped. libkrun put
a new listing number into the offsets on every read from 0, so after one reader that stopped early (one
`readdir`, then close) no later offset matched, and every listing of that directory went to the host
until the guest dropped the inode. The number is now a hash of the listing's content: an unchanged directory repeats its
offsets, a changed one does not. Equal listings share one snapshot with a reader count.

A = `lab/round27`, B = `lab/round28` (only the library swapped), order A B B A A B, fresh boot each
(`bench/round28-ab.sh`, `results/round28/ab.csv`). Medians of all blocks:

| Test | A | B |
|---|---|---|
| Symfony 404, p50 | 63.4 ms | 39.3 ms |
| list 500 vendor directories, per directory | 2.1 µs | 2.0 µs |
| the same after each was opened and abandoned once | 38.4 µs | 2.0 µs |

Step 3 (B) ran 46–53 ms with higher user time too, so something else on the Mac took CPU; it is in the median.
Side by side, Docker VMM needs 44.2 ms for the same request and krun B 37.9 ms (`engines.csv`).

No regression on tar, find, grep and rm of a vendor tree (`fs.csv`, 3 runs each, one boot per side).
`bench/round28-coherence.sh`: 40 host changes (create, delete, rename) under early-stopping and parallel readers, 0
wrong listings. 128 unit tests pass, one new.

The full Lando app (`bench/round28-lando.sh`, `lando.csv`; A B B A A B, fresh boots, requests from the php container, so
without the Lando proxy), medians:

| Test | A | B | Docker VMM (run 1 only) |
|---|---|---|---|
| `api_warm` (60 requests) | 66.0 ms | 41.3 ms | 40.2 ms |
| `http_static_x50` | 3.79 s | 2.58 s | 2.62 s |

Docker VMM runs 2-6 are invalid: every request took about five times as long (0.22 s, 11.7 s) from run 2 on, cause
unknown. Its column therefore rests on a single run.

**The other candidates**

| Candidate | Verdict | Evidence |
|---|---|---|
| Guest kernel reservation | worth it, small | swiotlb holds 64 MiB and its high-water mark stayed 0 in the boots measured. `swiotlb=2048` leaves 4 MiB: guest +61 MiB, `phys_footprint` −52 to −56 MB (`swiotlb.csv`). The rest is mostly page structs and kernel image. Set by `provision.sh` |
| Barrier on FLUSH | not worth it | libkrun's macOS default is `SyncMode::Relaxed`, a plain `fsync`: 18–20 µs per 4 KiB write on the host. `F_BARRIERFSYNC` 104–144 µs, `F_FULLFSYNC` 1.1–1.3 ms (`hostsync.csv`). A barrier would be stronger and slower |
| Page cache counted twice | no new lever | reading the trees took `phys_footprint` from 1767 to 3531 MB for 1.0 GiB of cache; dropping it gave 2099 MB. The trim timer already does this after a minute idle; earlier trimming costs warm reads |
| Start time | not worth it | guest userspace 2.3 s, Docker up at 3.3 s after boot; cloud-init's final stage is the largest unit and carries Lima's own boot scripts |
| E-core behaviour, QoS | not worth it | the 404 takes 144–209 ms under `taskpolicy -b`, nearly all PHP CPU time. QoS classes changed nothing unloaded (round 7); under load they are unmeasured |
| Own: PHP-FPM syscall profile | done | after the fix the largest item is 7560 `newfstatat` per request at 0.7 µs (5.3 ms), served from the guest cache |

## Round 29: symlink cache, larger requests (2026-12-27, battery 31 %)

`bench/round29-micro.sh`, order B P P B, fresh boot each; B = `lab/round28`, P = B plus both changes. Data
`results/round29/micro.csv`.

| Test | B | P |
|---|---|---|
| stat through a symlink / direct | 3.03-3.05 / 0.69 µs | 0.69-0.71 / 0.68 µs |
| `readlink` | 2.5 µs | 0.32 µs |
| 1 GiB read, buffered / O_DIRECT | 3309-4626 / 8468-9218 MiB/s | 3394-4810 / 8855-9102 MiB/s |

- `CACHE_SYMLINKS`: worth it, one line. Saves 2.3 µs per resolved link. Host retargets (unlink + symlink, rename over)
  under a reading container: 0 of 10 stale. No application gain measured yet.
- `max_pages` counted in 4 KiB guest pages (1 MiB instead of 256 KiB per request): dropped, no measurable effect.

## Round 30: native macOS vs krun for Vite and TYPO3 (2026-12-27, battery 28-26 %, low power mode off)

The same two projects on the Mac, on a krun bind mount and in a named volume (for Vite only `node_modules` is in the
volume), libkrun `lab/round29`, 11 CPU / 8 GiB. `bench/round30.sh`, sides in turn, 3 runs, `results/round30/normal.csv`.
Vite 8.4 with antd, recharts and 1500 generated source modules, Node 24.20 on both sides; the dev tests start the server
and fetch all 1521 modules over 6 connections. TYPO3 14.3 base distribution, SQLite, PHP 8.6.1 built-in server, OPcache
on, timestamps checked on every request. All rows in seconds, medians, ratio to native:

| Test | native | bind mount | volume |
|---|---|---|---|
| rm node_modules | 2.52 | 3.93 (1.56x) | 0.25 (0.10x) |
| npm install, warm cache | 2.28 | 5.23 (2.29x) | 3.22 (1.41x) |
| dev server, dependencies rebuilt | 2.22 | 2.12 (0.96x) | 1.89 (0.85x) |
| dev server, warm | 1.43 | 1.60 (1.12x) | 1.60 (1.12x) |
| vite build | 0.56 | 0.45 (0.81x) | 0.42 (0.75x) |
| typo3 cache:flush | 1.42 | 1.31 (0.92x) | 0.75 (0.52x) |
| first page after the flush | 0.267 | 0.278 (1.04x) | 0.211 (0.79x) |
| frontend, warm | 0.029 | 0.026 (0.91x) | 0.025 (0.85x) |
| backend login, warm | 0.018 | 0.018 (1.01x) | 0.018 (1.01x) |
| typo3 cache:warmup | 1.43 | 1.40 (0.98x) | 1.04 (0.72x) |
| typo3 list | 0.096 | 0.047 (0.49x) | 0.045 (0.47x) |

Everything but bulk creates and deletes is within about 12 % of native or faster. The warm dev server is as slow with
`node_modules` in a volume, so that gap is not `node_modules` on the share; the sources stayed on it in both cases.

The `frontend, warm` row is unreliable: single runs jump between about 16 and 46 ms on every side, cause unknown. Four
blocks of 25 requests on a server without a preceding cache flush gave 15.6 ms native and 13.0 ms on the bind mount
(low power mode).

Limits: the container's PHP is a ZTS build, Homebrew's is NTS. The TYPO3 site is empty and uses SQLite. Requests start on
the same side as the server, so port forwarding is not in the numbers. HMR latency is not measured. The host file cache
was warm. The npm cache is a named volume in the container.

### Low power mode, as a stand-in for a slower Mac (battery 24-23 %, `lowpower.csv`)

| Test | native | bind mount | volume |
|---|---|---|---|
| rm node_modules | 3.47 | 5.39 (1.55x) | 0.40 (0.11x) |
| npm install, warm cache | 2.92 | 5.99 (2.05x) | 4.49 (1.54x) |
| dev server, dependencies rebuilt | 2.46 | 2.62 (1.06x) | 2.35 (0.96x) |
| dev server, warm | 1.69 | 2.09 (1.23x) | 2.04 (1.21x) |
| vite build | 0.73 | 0.62 (0.84x) | 0.58 (0.80x) |
| typo3 cache:flush | 1.52 | 1.82 (1.20x) | 1.09 (0.72x) |
| first page after the flush | 0.372 | 0.405 (1.09x) | 0.319 (0.86x) |
| backend login, warm | 0.028 | 0.028 (0.99x) | 0.027 (0.95x) |
| typo3 cache:warmup | 2.16 | 2.13 (0.99x) | 1.58 (0.73x) |
| typo3 list | 0.148 | 0.072 (0.49x) | 0.066 (0.45x) |

The ratios stay close to those at full speed; `cache:flush` and the dev server lose about 10 to 30 points. `frontend,
warm` is left out (16-46 ms, see above). Low power mode lowers clocks but keeps the core count, so this is not a
measurement of an older Mac.

### Where npm install spends its time

`npm-requests.csv` (ftrace, `rm` plus install): the install alone sends about 290,000 FUSE requests for 32,817 files, 9
per file: 2-3 LOOKUP, CREATE, 1.7 WRITE, GETATTR, a GETXATTR of `security.capability` that always answers ENODATA, FLUSH,
RELEASE. In a 5 s sample of krunkit the host's `open(O_CREAT)` is the largest file system call; native pays that too.
More libuv threads do not hide the latency, they make it worse (`npm-threads.csv`, low power mode): bind mount 5.8 s with
4 threads (default), 6.4 s with 8, 6.9 s with 16; the volume is
slower with more threads too. Runs 4-6 (2 against 4 threads) are invalid: the Mac slowed down, 4 threads took 6.9-8.3 s.

To rebuild the projects: `npm create vite@latest vite -- --template react-ts` plus antd, @ant-design/icons, lodash-es,
date-fns and recharts in `results/r30/native`, a copy without `node_modules` in `results/r30/krun`; `composer
create-project typo3/cms-base-distribution t3` in `results/r30/krun` with a `php:8.6-cli` image `r30php` (intl, zip, gd,
opcache); then `bench/round30.sh setup`.

## Round 31: OrbStack vs krun (2026-12-28, battery 54-47 %, low power mode off)

OrbStack 2.3.2 (engine 29.10.2, guest kernel 7.3.7) against the release krun-lab-20261227-2 (libkrun `lab/round29`) in a
test VM, 11 CPU and 16 GiB each, both running at the same time. Projects of round 30, `ENGINES="krun=colima-ktest
orbstack=orbstack" bench/round30.sh`, engine order flipped every run, 3 runs, `results/round31/files.csv`. The Mac was not
idle (load average 9-16, a third VM was up). Medians, ratio to native:

| Test (s) | native | krun bind | OrbStack bind | krun volume | OrbStack volume |
|---|---|---|---|---|---|
| rm node_modules | 3.54 | 5.91 (1.67x) | 3.65 (1.03x) | 0.29 (0.08x) | 0.42 (0.12x) |
| npm install, warm cache | 2.74 | 6.50 (2.37x) | 4.23 (1.54x) | 3.88 (1.42x) | 2.65 (0.97x) |
| dev server, dependencies rebuilt | 2.34 | 2.10 (0.90x) | 2.22 (0.95x) | 2.01 (0.86x) | 2.02 (0.86x) |
| dev server, warm | 1.39 | 1.62 (1.17x) | 1.67 (1.21x) | 1.67 (1.21x) | 1.63 (1.18x) |
| vite build | 1.71 | 2.36 (1.38x) | 2.28 (1.34x) | 2.26 (1.33x) | 2.25 (1.32x) |
| typo3 cache:flush | 1.30 | 1.33 (1.02x) | 1.10 (0.85x) | 0.93 (0.71x) | 0.80 (0.62x) |
| first page after the flush | 0.285 | 0.286 (1.00x) | 0.289 (1.02x) | 0.247 (0.87x) | 0.231 (0.81x) |
| frontend, warm | 0.029 | 0.027 (0.91x) | 0.025 (0.86x) | 0.027 (0.92x) | 0.024 (0.83x) |
| backend login, warm | 0.018 | 0.019 (1.04x) | 0.021 (1.16x) | 0.018 (1.00x) | 0.016 (0.90x) |
| typo3 cache:warmup | 1.45 | 1.52 (1.05x) | 1.45 (1.00x) | 1.11 (0.76x) | 1.02 (0.71x) |
| typo3 list | 0.096 | 0.048 (0.50x) | 0.048 (0.50x) | 0.044 (0.46x) | 0.039 (0.41x) |

`rm node_modules` of the engine that ran first in run 1 is dropped (nothing to delete yet), so krun's rows have 2 values.
`vite build` is slower in absolute terms than in round 30 on every side; compare within this table only.

Everyday numbers (`bench/round31-daily.sh`, `daily.csv`, medians):

| Test | krun | OrbStack |
|---|---|---|
| start until `docker run` works (5 runs) | 6.44 s | 0.68 s |
| idle CPU, one sleeping container | 1.25 % | 0.43 % |
| `phys_footprint`, fresh boot | 1802 MB | 326 MB |
| new HTTP connection Mac to container, p50 | 1.05 ms | 1.34 ms |
| HTTP keep-alive, 16 parallel | 21.8k req/s | 61.3k req/s |
| download from a container | 1.5 GB/s | 4.9 GB/s |

`phys_footprint` counts krun's host-written guest cache twice (round 26) and OrbStack's not: single-counted
(`--vmObjectDirty`) a later sample gave 1249 against 506 MB. No memory measurement after load.

**Verdict.** Level on PHP pages and the Vite dev server. OrbStack is clearly ahead on start time, memory, deleting and
installing `node_modules` on the bind mount, and HTTP throughput; krun only on new HTTP connections, by 0.3 ms. The bulk
write gap of rounds 20 and 30 is not a limit of the platform: OrbStack deletes at native speed on the same APFS.

## Round 32: closing the gap to OrbStack (start, HTTP, file changes, memory)

Causes of the differences of round 31, found with traces of our own VM and with timings of OrbStack from outside, and
fixes for those we can fix. M3 Pro on battery (44 to 23 %), low power mode off, test VM with 11 CPU and 16 GiB. Data:
`results/round32` (`ab.csv` switches one thing at a time, `daily.csv` is `round31-daily.sh` with every fix).

| | release 20261227-2 | round 32 | OrbStack |
|---|---|---|---|
| `colima start` until Docker answers (s) | 5.42 | 3.42 | |
| start until `docker run` works (s) | 6.44 (round 31) | 4.54 | 0.65 |
| HTTP keep-alive, 16 parallel (req/s) | 24.8k | 35.9k | 69.3k |
| `rm -rf node_modules`, bind mount, 27k files (s) | 3.88 | 3.41 | 3.02 |
| `npm ci`, bind mount, warm cache (s) | 3.95 | 3.61 | 3.20 |
| phys_footprint after a fresh boot (MB) | 1839 | 1649 | 252 |
| idle CPU (%) | 2.24 | 2.26 | 0.58 |

HTTP, files, memory and idle of the two krun columns were measured alternately. Idle CPU was higher than in round 31 for
every engine, so only the comparison within this round counts.

What was slow, and the fix:

- **Boot stalls for 0.8 s.** systemd ignores mount events for a second once it has seen 5, and everything that
  touches `/proc/sys/fs/binfmt_misc` (binfmt, timesyncd's sandbox) waits for its automount. Kernel argument
  `SYSTEMD_DEFAULT_MOUNT_RATE_LIMIT_BURST=100` (`provision.sh`).
- **Lima sleeps between its checks**, up to 1.6 s at that point. `lab/round32` waits in the guest instead, in steps of 50 ms.
- **Colima runs a guest command for every small step**, 40 to 50 ms each. `lab/round32` skips rewriting its settings and the
  DNS setup if nothing changed.
- **Colima stops Docker at boot** to mount the data disk and starts it again a second later, after everything else.
  `lab/round32` starts it right after the mounts. (`systemctl enable docker` is not a fix: Docker would first run on the
  root disk.)
- **docker-proxy** copies every published connection in user space. `userland-proxy: false` lets the kernel forward it.
  Lost: `[::1]:<port>` inside the VM. From the Mac, `127.0.0.1` and `localhost` work, `[::1]` does not work with or without
  the proxy; container to `host.docker.internal`, to the gateway and to itself still work.
- **File changes in parallel**: with 4 writers, 4 polling vCPUs and 4 workers want 8 fast cores and there are 5.
  `KRUN_FS_INLINE=2` (requests served on the vCPU) needs no worker for them. Reads, 1 GB writes and stats are unchanged;
  negative lookups cost 2.5 µs more.
- **Block readahead of 8 MiB** filled the page cache during boot; 128 KiB saves about 190 MB and reads at the same speed.

Tried without success: more FUSE queues; `KRUN_FS_INLINE=0`; longer `poll_us`; Lima's gRPC port forwarder (HTTP
unchanged); `create` answering from the new file descriptor instead of a path lookup, and closing files outside the
handle table's lock (libkrun, both no gain, dropped); keeping a directory's owner and mode valid in the guest after
a create in it (kernel probe: parallel unlink faster, create unchanged).

Still open: creating files with 4 writers takes about 250 µs each, on OrbStack 105 µs. The Mac needs 86 µs for the same
work, so the time is lost in the VM. The rest of the start time is Lima's and the VM's own start (2.5 s until ssh
answers) and Ubuntu's boot; OrbStack boots a small system of its own. Its memory advantage was not explained.

A fresh install with the changed `install.sh` and the new binaries passed all its checks. Not tested: an update of an
existing install; `KRUN_FS_INLINE=2` in low power mode and on E-cores only, where round 9 saw always-inline lose.

### What OrbStack's published sources show

`orbstack/linux-macvirt` is one squashed commit of June 2023 on Linux 6.3.9, 44 changed files; it predates OrbStack's own
VMM (1.6, 2024), and the current kernel is 7.3.7. `orbstack/securefs` is a Go library for path-safe file access,
`orbstack/patches` holds qemu-user patches; neither is about speed. Read, not copied:

| Their change | Here |
|---|---|
| virtiofs completions handled in a threaded interrupt, without a workqueue | candidate: our module still hands them to a worker when polling gave up |
| no FLUSH request on close, for all files | only for read-only opens here; for written files it hides write errors at `close()` |
| argument buffers from a slab cache, 36 scatterlist entries on the stack | small, untested |
| disk flushes at most once per second | rejected: a power cut can lose data that was reported as synced |
| network: checksums and segmentation offload always on | not compared |
| memcg statistics every 5 s, no I/O scheduler on virtio-blk | small, untested |

From the running OrbStack VM (sysctl, `/proc`): `vm.stat_interval=30`, `vm.dirty_writeback_centisecs=1500`,
`vm.compaction_proactiveness=0`, `vm.swappiness=20`, `cgroup.memory=nokmem,nosocket`, RCU callbacks offloaded, an
erofs root, 215 MB used and 20 MB page cache in the guest; ours has 567 and 480 MB.

Those settings together (plus `init_on_alloc=0`, `kernel.watchdog=0`) in our VM, two alternating runs with a running
nginx: idle CPU 3.15/2.95 to 2.55/2.40 %, HTTP and file operations unchanged.

What wakes the idle VM: pausing `lima-guestagent` took krunkit from 1.90 to 0.90 %, pausing containerd and dockerd as
well to 0.50 % (one run). Its 3 s port scan is part of that: `--tick 60s` gave 2.00/1.80 % against 2.30/2.45 %. The tick
cannot simply be raised, because only it notices closed ports; new ones are reported by eBPF.

## Round 33: krunfs, a file system that asks the Mac less often

On AC power, M3 Pro (5 P, 6 E cores), test VM with 11 CPU and 16 GiB. krunfs (`krunfs/` in the module
repository) is a patched copy of the kernel's FUSE file system; libkrun `lab/round33` is the matching host side.
Data: `results/round33/{npm,options,final}.csv`. Load is 11 busy loops on the Mac.

| Median (s) | before | now (`fast=95`) | OrbStack |
|---|---|---|---|
| `npm ci`, 27k files | 3.69 | 2.78 | 3.02 |
| `rm -rf node_modules`, 27k files | 3.44 | 2.60 | 2.87 |
| `npm ci`, 5k files | 1.20 | 1.02 | 1.01 |
| `npm ci`, 27k files, load | 7.45 | 6.98 | 4.89 |
| `rm -rf node_modules`, 27k files, load | 3.28 | 2.65 | 2.07 |
| `npm ci`, 5k files, load | 3.40 | 3.55 | 2.83 |

"before" was measured hours earlier. An idle Mac is level with OrbStack or slightly ahead; a busy one is not. The 5k value
under load is unsteady: 4.13 and 3.55 in the two final runs, medians of 3.1 to 3.3 in the 64 runs between them, for no reason found.

| Idea | Result | |
|---|---|---|
| Answer names, modes and xattrs in the guest (bits 1 to 16) | 72,000 LOOKUPs of `npm ci` become 578 | kept |
| Keep changed directories open on the host | `rm` 7 to 10 % faster, also on E-cores | kept |
| RELEASE on the vCPU instead of the worker | `npm ci` 5 to 7 % faster, 16 % less CPU | kept |
| FORGET without waking the worker (bit 64) | `rm` under load 0.56 to 0.48 s | kept |
| RELEASE without waking the worker | `npm ci` under load 19 % slower | rejected |
| No FLUSH request | no difference | rejected |
| Guest idles by polling (`guest/krun-idle`) | thread ping-pong 1.28 to 0.39 s, npm unchanged | rejected |
| Completion on a high-priority queue or a FIFO thread | no difference; FIFO 3 % slower under load | rejected |
| Fewer cloud-init modules | start time unchanged | rejected |
| Lima agent woken by eBPF events, 30 s tick | idle CPU 1.80 to 1.45 % (mean of 3) | kept, lima `lab/round32` |
| Quiet kernel settings in `provision.sh` | idle CPU 1.45 to 1.25 %, npm unchanged | kept |
| Page cache down to 128 MiB after ten idle minutes | about 300 MB less on the Mac, next full scan of 27k files 0.8 instead of 0.3 s | kept |

Not built: deleting in parallel or in the background (errors would arrive after `rm` has returned), collecting requests
with a timeout (npm waits for each answer), a new transport (it could save about 10 of 58 µs per file), `node_modules`
in a volume (works today, but the editor on the Mac does not see it), syncing files into the VM, vmnet, a custom init.

- **E-cores are not solved.** With the P-cores kept busy, `npm ci` of 5k files jumps between 6 and 17 s from run to run
  (medians 11 to 15 s); OrbStack had 7.4 s. With six more busy loops it is the other way round: 14 to 16 against 24 s. The two libkrun options make no difference (16 pairs: 0.4 ± 0.6 s).
- **Correct:** 343 installs in ten minutes with 11 GiB of the VM in use gave the same tree each time; a full volume reports
  ENOSPC, and the volume can be ejected; chmod on the Mac, other upper/lower case and 200 races for one name behave as
  without krunfs. One difference: a directory just deleted on the Mac is noticed by `mkdir` after about 20 ms instead of 1.
- **Memory after load:** with 25 containers of 100 MB started and removed, OrbStack is back at 0.4 GB after five seconds, krun at
  4.2 GB after 95 s (3.8 GB before, from the npm runs). The trim after ten minutes was not measured there.
- **Start** is unchanged: 4.5 s. "Docker answers" took 4.2 s, not the 3.42 s of round 32; the reason is not known.
- `install.sh` over an existing installation takes 33 s, passes its checks and keeps volumes.

### OrbStack seen from inside its VM

Observation only (`/proc`, FUSE tracepoints, micro benchmarks), nothing decompiled. The Mac was compiling at the same time:
the counts hold, the times are approximate, and there is one traced run under load.

| Median (µs) | LOOKUP | WRITE | RELEASE | CREATE | UNLINK |
|---|---|---|---|---|---|
| idle | 7 | 11 | 9 | 57 | 49 |
| 11 busy loops on the Mac | 9 | 18 | 27 | 117 | 60 |

- **Not fewer requests, cheaper ones.** `npm ci` of 5k files sends 37,746, half of them LOOKUPs. Every reply arrives on the CPU
  that asked, and `rm` has 0.004 context switches per request (0.034 under load). There is no virtio bus in the guest.
  That it is a direct hypercall is inferred from function names.
- **It is told when the Mac takes a vCPU away** (steal time in `/proc/stat`). Function names suggest that the holder of a
  lock is then favoured. This may explain the lead under load; not proven.
- **Waking another CPU is not faster than usual:** a pipe round trip takes 1 µs when Linux places both threads, 14.5 µs
  pinned to two CPUs.
- **Memory:** no systemd, udev or sshd, only an init, dockerd and containerd. Page cache unused for about 95 s is dropped in
  one step (2,045 to 6 MB).
- **Start:** dockerd is launched 0.19 s after the kernel.

## Round 34: priority on a busy Mac, and memory that comes back

2026-12-29, AC, M3 Pro, `ktest` with 11 CPU, krunfs, OrbStack 2.3.2. Data: `results/round34/`. Few runs per value (2 to 8).

**The load gap was scheduling.** With 11 busy threads on the Mac, `npm ci` of 5k files (s):

| VM started from | default priority (31) | vCPUs at 37 | OrbStack |
|---|---|---|---|
| a shell | 3.2–3.5 | 1.1–1.2 | 2.7–2.8 |
| a LaunchAgent, `ProcessType` Interactive | 15–19 | 1.1–1.4 | |
| a LaunchAgent without `ProcessType`, as shipped until now | priority 20; 5.7 to over 60 | | |

- `krun-autostart` now sets `ProcessType`. Why a LaunchAgent is slower than a shell at the same priority is not known.
- A fixed 37 is too much: a guest computing on 11 vCPUs left the Mac 5 % of its own throughput. libkrun therefore raises the
  vCPUs only while the VM uses less than a third of the CPUs: 45 % for the Mac, as before (OrbStack 53 %). While `npm ci` runs
  in a loop, the Mac keeps about 60 %, next to OrbStack 80 %.
- With that: a project of 14,600 files under load 2.6–2.7 against 3.8–4.4 s, `rm` 1.3–1.5 against 1.2–1.3 s; five user-interactive threads on
  the P-cores, 5k files: `npm ci` 2.5–2.8 against 3.9–4.9 s, `rm` 0.5 against 0.5–0.9 s.

**Memory after load** (three `npm ci`, then 25 containers of 100 MB removed; `phys_footprint`, MB, one run):

| | before the load | loaded | +5 s | +90 s | +270 s |
|---|---|---|---|---|---|
| krun | 1617 | 5311 | 4020 | 2843 | 1667 |
| OrbStack | 451 | 3431 | 452 | 442 | |

- Most page cache belonged to removed containers, whose cgroups no longer age. `krun-mem-trim` now drops what nobody has used
  for about four to six minutes, instead of all but a fixed amount after a quiet period.
- The kernel parked about 1.1 GB of freed pages in per-CPU lists and never reported them. A low limit all the time costs 11 to
  19 % per page fault, so the timer empties the lists every 30 s when they hold more than 256 MB.
- Still open: the first minutes, and the 1.6 GB at rest.

## Round 35: sharing more than the home directory (2026-12-29)

`/private/tmp` and `/private/var/folders` are now shared by default.

- libkrun reported host changes for the first share only, and the guest agent gave up on a second one, so every share fell
  back to timeouts of one second. The agent now connects once per mount and names it by its tag. A host edit is visible
  in a container after 0.08–0.10 s on each share.
- Docker and containerd run in a mount namespace of their own, in which `/tmp` is the Mac's. On the guest's own `/tmp`,
  `systemd-tmpfiles` would delete the Mac's files. The forwarded SSH agent's socket lies there too, so Lima now links
  it through a second mount of the guest's `/tmp`; without that, containers using the agent did not start.

`/Volumes` stays out. Tested with disk images and the system calls the server uses:

- APFS (also case-sensitive) and HFS+ work through `/.vol`, and one FSEvents stream on `/Volumes` also covers disks attached
  later. ExFAT and FAT have no `/.vol` paths, so everything below their root fails.
- macOS gives the device number of a detached volume to the next one: `/.vol/<dev>/<ino>` recorded for the first volume
  opened files of the second in 3 of 3 tries. libkrun has to forget a volume's inodes when it goes away.
- Files the server keeps open for reading block ejecting. Seen in the VM as well: `Resource busy` after a container had
  read from the volume. A DiskArbitration approval callback that closes them is enough.

**APFS volumes on the internal disk** (made with Disk Utility) are always attached, so neither problem applies. `install.sh`
now finds and shares them (`krun-volumes`). Tested with an image holding a normal and a case-sensitive volume: reading,
writing, renaming, links, writing as another user and host edits work, started from a shell and at login, with each volume
shared or `/Volumes` as a whole. Lima refuses to start when a shared directory is missing; Colima now leaves out a volume
that is not mounted and shares it again at the next start.

**SSH agent without an agent container.** The forwarded agent was linked at `/run/host-services/ssh-auth.sock` already, but only
root in a container could use it (mode 600). Lima now opens the socket; the directory around it still keeps other users of the
VM out. `libexec/colima` picks up an `IdentityAgent` from the SSH config through a link that is switched after the start, since
ssh forwards nothing when the agent does not answer at that moment. Tested in a VM: uid 0 and 33 list the keys, an agent
started after the VM is found, and the VM starts without any agent.

## Round 36: Vite and TYPO3 with krunfs (2026-12-29, battery 98-97 %, low power mode off)

`ENGINES="=colima-ktest" ROUND=round36 bench/round30.sh run files 3`, same projects as round 31, bundle
krun-lab-20261229-5. Medians in seconds. The Mac was much less busy than in round 31 (load 2.5 instead of 10 to 16), so
only the factors to the Mac itself compare across the rounds. OrbStack was not measured again.

| test (bind mount) | Mac | krun | factor now | krun round 31 | OrbStack round 31 |
|---|---|---|---|---|---|
| `npm install` | 2.50 | 3.70 | 1.48 | 2.37 | 1.54 |
| remove `node_modules` | 3.06 | 3.22 (2 runs) | 1.05 | 1.67 | 1.03 |
| Vite dev server, cold | 2.17 | 2.08 | 0.96 | 0.90 | 0.95 |
| Vite dev server, warm | 1.28 | 1.53 | 1.19 | 1.17 | 1.21 |
| Vite build | 1.53 | 1.96 | 1.28 | 1.38 | 1.34 |
| TYPO3 `cache:flush` | 0.96 | 1.20 | 1.24 | 1.02 | 0.85 |
| TYPO3 `cache:warmup` | 1.33 | 1.33 | 1.00 | 1.05 | 1.00 |
| TYPO3 first page after the flush | 0.24 | 0.26 | 1.08 | 1.00 | 1.01 |

Installing and removing packages gained most. `cache:flush` has not: 1.20 s on the bind mount against 0.69 s in a named
volume, so it is the next candidate. The first `npm install` took 5.2 s with an empty npm cache.

## Round 37: what `cache:flush` was waiting for, and faster cold reads (2026-12-30, on AC power, low power mode off)

M3 Pro, test VM with 11 CPUs and 8 GiB, same projects as rounds 31 and 36. "Bind" is a bind mount of a Mac folder,
"volume" a named Docker volume. Medians; the variants took turns. Raw data: `results/round37/`.
These changes are in krun-lab-1.0.1 and newer.

### Why `cache:flush` took 1.24 times as long as on the Mac

On its own it did not: with warm caches it takes 0.81 s on the bind mount, 0.93 s on the Mac and 0.69 s in a volume
(`flush.csv`). With empty guest caches it takes 1.17 s (volume 0.95 s, `flush-cold.csv`), and in the benchmark they were
empty:

1. An `npm install` on the Mac produces more file events than FSEvents keeps. macOS then reports "events dropped", 20 to
   40 times per install, even to a watcher that does nothing.
2. libkrun has to assume that anything may have changed and tells the guest to distrust every name it knows.
3. Linux threw the names away, and with each name the inode and the cached contents. `cache:flush` then sent 20,511
   requests (410 ms) instead of 9,484 (137 ms), as many as after `drop_caches`.

Any large change on the Mac had this effect: `npm install`, a branch switch, a build. Work inside the guest never did.

krunfs now keeps inodes, pages and listings after lost events and looks every name up again. Contents stay only if mtime,
ctime and size are unchanged. libkrun also reads events at a high priority, so fewer get lost (22 to 4 per install,
`drops.csv`).

| `cache:flush` | before | now | Mac | volume |
|---|---|---|---|---|
| right after an `npm install` on the Mac | 1.23 | 0.87 | - | - |
| warm | 0.80 | 0.77 | 0.93 | 0.69 |

### A bug found on the way: EBADF after a cold lookup

A stress test (`bench/round37-lost-events.py`) failed on the **released** version: 38 to 83 files per round could not be
opened (`EBADF`) for up to 60 s. libkrun found a file's inode under a read lock but counted the new reference after
releasing it; a FORGET in between removed the inode. Two first lookups of one file could also replace each other. Both
now happen under the lock, with a unit test that fails on the old code. This needs many readers while the guest drops
names, so it is rare in daily use, but it is worth shipping without the rest.

### Other improvements

Seconds, with an empty guest cache ("cold") or a second time ("warm"). "Before" is round 36's version.

| test | before | now | Mac |
|---|---|---|---|
| read 37,000 files of `node_modules`, cold | 2.55 | 1.36 | 0.85 |
| the same, warm | 1.72 | 0.63 | 0.80 |
| read 15,000 files of a TYPO3 `vendor`, cold | 1.08 | 0.65 | 0.44 |
| the same, warm | 0.27 | 0.21 | 0.38 |
| both trees, 6 readers, cold | 1.66 | 0.97 | - |
| list `node_modules` with attributes, 40,000 entries, cold | 0.24 | 0.19 | 0.13 |
| list `vendor` with attributes, 18,500 entries, cold | 0.17-0.19 | 0.13 | 0.13 |

| change | effect |
|---|---|
| libkrun evicts cached file descriptors at random instead of oldest first, and keeps 32,768 | a tree larger than the cache no longer misses on every file: 1.72 to 0.81 s warm |
| the contents of a file up to 32 KiB come with the reply to OPEN | one request less per file: 2.55 to 1.97 s cold |
| RELEASE of a file that was only read goes with the next request, after 4 ms at the latest | 1.63 to 1.34 s cold, 0.85 to 0.62 s warm |
| libkrun marks the last entry of a directory, krunfs does not ask again | 5 % of a cold listing |
| attributes of a directory's files with one `getattrlistbulk()` instead of an `lstat()` each (APFS only) | a cold listing 0.24 to 0.19 s and 0.19 to 0.13 s; no change when the files are read too |

### The whole series again

`ENGINES="=colima-ktest" ROUND=round37 bench/round30.sh run final 3`

| test | Mac | bind | factor now | round 36 | volume |
|---|---|---|---|---|---|
| `npm install` | 2.36 | 3.50 | 1.48 | 1.48 | 3.61 |
| remove `node_modules` | 3.19 | 3.49 | 1.10 | 1.05 | 0.25 |
| Vite dev server, cold | 2.22 | 2.11 | 0.95 | 0.96 | 2.01 |
| Vite dev server, warm | 1.34 | 1.57 | 1.17 | 1.19 | 1.61 |
| Vite build | 1.61 | 2.08 | 1.29 | 1.28 | 2.05 |
| TYPO3 `cache:flush` | 1.00 | 0.89 | 0.90 | 1.24 | 0.72 |
| TYPO3 `cache:warmup` | 1.38 | 1.31 | 0.95 | 1.00 | 0.99 |
| TYPO3 first page after the flush | 0.25 | 0.25 | 1.00 | 1.08 | 0.22 |

`npm install`, build and dev server are now as fast on the bind mount as in a volume. What is left of their distance to
the Mac is CPU and memory work in the VM, not the file system.

### Tried or measured, not adopted

| idea | result |
|---|---|
| larger pages for programs (`hugepages-16kB` = always) | build -4 %, dev server -3 %; 16 to 64 kB: dev server -6 %, but 80 to 95 MB more memory with 24 containers |
| longer cache timeouts than 60 s | the first request after a minute of rest takes 60 to 73 ms instead of 17 (Mac 25 to 34); beyond 60 s only file events would tell the guest about changes, and those get lost |
| checking the owner attribute relative to the directory | about 1 of 3.6 µs per file in a listing, but needs a per-thread working directory, which could block ejecting a volume |
| keeping pages a program has just written | would save about 22 µs on the first read of each file; needs a new protocol for the mtime |
| opening files ahead, deferred open | not built: `open()` costs 15 to 17 µs on the Mac in every form |
| opening cached files with `O_EVTONLY` | 8.5 instead of 10.5 µs per open and close, and a volume could be ejected although the guest has read from it (today, as before, it stays busy). Not done: libkrun must first forget the inodes of an ejected volume, as macOS gives its device number to the next one |
| parallel creates (open since round 32) | 4 writers 53 to 63 µs per file, Mac 32; the 250 µs of round 32 are gone |

### Memory

| | MB (`phys_footprint`) |
|---|---|
| after boot | 1470-1535 |
| after 7 minutes of rest | 1131 |
| under load (3 `npm install`, 2.5 GB in processes) | 5334 |
| 5 s / 30 s / 2 min / 4 min after the load | 3212 / 2692 / 2487 / 1995 |

At rest, no single part is large: programs 127 MB, page cache 150, the kernel's own 221, free pages in per-CPU lists 110
to 180; some host-written pages count twice. Dropping all caches does not go below the value after 7 minutes. A much
smaller VM would need a smaller guest system.

After the load, the guest has most of the memory free within 10 s, and libkrun has released it with `MADV_FREE`: macOS
takes it when it needs it, but keeps counting it. With `MADV_FREE_REUSABLE` the number falls to 1107 MB after one
minute, but the pages stay resident all the same, and the next load is undercounted (2611 MB shown for about 5000).
That only improves the display, so it was reverted. Nothing was changed for memory.

### What a second review found

An independent review of the finished branches found four faults; all were checked, three reproduced and all fixed.

| fault | shown by | fix |
|---|---|---|
| attributes read with `getattrlistbulk()` could be older than an event about the file, because the rest of a large directory was read before its inodes were known | `bench/round37-listing-race.py`, files appended on the Mac while the guest lists 20,000 names: 3 wrong sizes in 142 rounds, up to 60 s long | attributes are read last, and a lookup asks again when an event was handled before its inode was known; the guest also distrusts replies that were on their way when a notification came. 0 in 354 rounds, and 0 in 1,666 with 5,000 names |
| a listing was dropped when its last entry was sent, but Linux asks for a page even if the program has room for less | `rm -rf` in Alpine (musl reads 2 KiB at a time) of ten files with 200-character names: "Directory not empty" | replies of one page neither end nor drop a listing. With larger buffers the program always has room for the whole reply: `getdents64()` with 300 bytes to 1 MiB and names of 5 to 250 characters, 288 cases, no name missing or doubled |
| reading a file with the reply to OPEN happens on a virtual CPU, which would wait if the file has to be downloaded from iCloud | not reproduced, by reading the code | such files (`SF_DATALESS`) are read by the worker as before |
| **also in the released version:** an unmount within 4 ms of a FORGET hung forever and blocked every other virtiofs mount | unmounting right after dropping 30,000 names: hung in round 22 | the timer wakes the host also when the mount is already gone. 100 rounds without a hang |

The fixes cost nothing measurable (`fixes.csv`): `cache:flush` after an `npm install` on the Mac 0.76 s before and after,
cold listings 0.23 and 0.14 s before and after.

### Checks

- `bench/round37-lost-events.py`: rewrites with the same size and a restored mtime, renames, deletes and chmod on the Mac
  during lost events. The first version of the krunfs change failed here and was fixed; the final one found no difference.
- 200 files rewritten in place with a restored mtime while guests read them cold: no stale file, no wrong length.
- 4 writers, 3 listers and constantly dropped names in the guest: 765,000 operations, no wrong size or name.
- Names, inode numbers, times and modes of 60,800 cold entries equal to the Mac's.
- 25 minutes of all of this at once: 296 rounds of lost events, 10 million operations in the guest, 9 times `npm ci` plus
  `git add`, `commit`, `fsck` and `checkout` of the 40,000 files with checksums compared on both sides: no difference, no
  kernel message.
- A full volume reports the error and keeps the other files intact.
- `bench/correctness.sh`, coherence checks of round 33 (Mac changes visible within 23 ms, 200 `O_EXCL` races), `poll_us`
  stress test, unit tests of libkrun (one unrelated clock test fails, only in release builds).
- After the fixes of the review, 11 minutes at once: 128 rounds of lost events, 2.5 million operations in the guest, 1,666
  rounds of changes during a listing, 919 rounds of `rm -rf` in Alpine, 4 times `npm ci` and git with checksums: no
  difference, no kernel message.
- Mixed versions: the new libkrun with the released module passes the same checks (correctness, coherence, 12 rounds of lost
  events, small `getdents64()` buffers, changes during a listing). The new module with the released libkrun lists and reads
  55,500 files correctly.

- Installing over krun-lab-20261230 in a second home directory: volume, container and files kept, the new module loaded,
  every check of the installer passes, uninstalling leaves nothing behind.

Not checked: hours of use, memory pressure on the Mac, low power mode, a file that is only in iCloud, OrbStack in
comparison.

### Shipping

libkrun `lab/round37` and the module `lab/round37` belong together. Until the module is rebuilt after an update, the new
libkrun runs with the released module; that is tested and only slower. The other way round works too, but keeps the `EBADF`
fault of the released libkrun. The fix for the hanging unmount is in the module.

The end mark is not negotiated. A released libkrun uses the same value for an ordinary listing with a chance of 1 in 2^31;
the new module would then show only the first part of that directory until it changes.

`fast` is 2015 by default and can be set back per bit in `/sys/module/virtiofs/parameters/fast`.

## Round 39: guest memory counted once (2027-01-01, on battery, low power mode on)

Activity Monitor showed more memory for the VM than it used. Guest memory was mapped with `mmap()` and then mapped into the
VM. Pages that the Mac writes into the guest, which is all file data read from its disk or from virtiofs, were counted
twice in `phys_footprint`.

libkrun now backs each 2 MiB block with a memory entry tagged for the ledger (`MAP_MEM_LEDGER_TAGGED`), so each page counts
once. Throw-away VM with 4 CPUs and 8 GB, `phys_footprint` in MB:

| state | before | after | really used |
|---|---|---|---|
| caches emptied | 940 | 839 | 838 |
| 800 MB held and freed | 1051 | 959 | 958 |
| 600 MB file written and read in the VM | 2237 | 1435 | 1432 |

This ends the double count. The VM does not use less memory than before, and memory values of earlier rounds are too high by
the pages counted twice. The number can still be too high after heavy work: macOS keeps counting pages that the guest has
freed and libkrun has released with `MADV_FREE`, until it needs them (round 37).

After three `npm ci` and 25 removed containers of 100 MB (11 CPUs, 16 GB, AC power, one run, `results/round39/memory.csv`):
1128 MB at the start, 4391 under load, 3197 after 5 s, 2831 after 90 s, 2526 after 4.5 min. OrbStack in round 34: 452 after
5 s, 442 after 90 s. Right after pulling a large image the same steps gave 5347 after 5 s and 3693 after 5.5 min.

The same steps in OrbStack 2.3.2, `phys_footprint` in MB. Not quite the same conditions: OrbStack ran with its own settings
(11 CPUs, 16 GB) and one project in it.

| state | Packlama | OrbStack |
|---|---|---|
| caches emptied | 839 | 481 |
| 800 MB held and freed | 959 | 483 |
| 600 MB file written and read in the VM | 1435 | 1086 |

Speed is the same within the noise (mean of 4, old and new): filling memory 397 and 398 ms, volume write 468 and 443,
creating 3,000 files 383 and 390, reading them 128 and 128, deleting them 161 and 158, a 400 MB file on a bind mount 350 and
363. The 14 macOS unit tests of the vmm crate pass, and the update from 1.1.4 keeps volumes and containers.

Not checked: hours of use, memory pressure on the Mac.

## Round 40: the download path of published ports (2027-01-01, AC power)

A published port runs curl, the `ssh` master of Lima, gvproxy, virtio-net, `sshd` in the guest, container. `ssh` and `sshd` take
almost one core each during a download, which limits it. Download of 2 GiB from nginx in MB/s, and HTTP keep-alive with
16 connections; mean of 3 alternating runs (range), `results/round39/vsock.csv`:

| path | 1.1.5: MB/s | req/s | 1 MiB buffers: MB/s | req/s |
|---|---|---|---|---|
| SSH, as shipped | 1702 (1463-1856) | 30.1k | 1546 (1261-1751) | 27.3k |
| gvproxy | 2822 (2641-3029) | 40.1k | 2982 (2960-3017) | 40.8k |
| vsock with a relay in the guest | 982 (941-1020) | 26.2k | 3075 (2361-3455) | 26.9k |

- "1 MiB buffers" sets `SO_SNDBUF` and `SO_RCVBUF` on the unix sockets of libkrun's vsock proxy. macOS gives them 8 KiB. The
  finding is from nixidae/libkrun, commit 5751da95 (Apache-2.0).
- Lima can use vsock for SSH only with systemd 256 or newer, Ubuntu 24.04 has 255. So nothing published uses this path yet.
- One HTTP run over vsock in each series gave no value, for an unknown reason.
- Ports published on 127.0.0.1 are not reachable through gvproxy, they need another path.
- Upload through a published port is 360 to 420 MB/s on both SSH and gvproxy. Earlier rounds called a download "upload".

Round 41 puts gvproxy and the buffers to use.

## Round 41: ports without SSH, no stall on a slow vsock reader, clean shutdown (2027-01-01, AC power)

Branches `lab/round41` of libkrun, Lima and Colima. Throw-away VM with 6 CPUs and 8 GB.

**Published ports** (Lima) go through gvproxy when the container listens on all addresses. Ports on 127.0.0.1 and everything
that gvproxy refuses stay with SSH. The forward ends with the host agent. Three alternating runs, 2 GiB from nginx:

| path | download MB/s | HTTP keep-alive, 16 connections, req/s |
|---|---|---|
| gvproxy, `-p 18181:80` | 3066, 3101, 3114 | 44.9k, 40.9k, 45.4k |
| SSH, `-p 127.0.0.1:18182:80` | 1194, 1692, 1217 | 32.2k, 32.9k, 33.1k |

A restarted container answered on the first try in 12 of 12 restarts. Services now see 192.168.5.2 as the client.
`LIMA_USERNET_PORT_FORWARDER=false` turns it off.

**vsock** (libkrun): fixes from libkrun 2.0 and nixidae/libkrun. With 1.1.5, one program on the Mac that stops reading from a
vsock connection blocks the others: all four requests made meanwhile timed out. Now they answer in 1 ms, and the slow
reader still gets all 2 GiB.

**Shutdown:** when the Mac was turned off, macOS ended the VM without telling the guest. The guest journals of two such
days stop in the middle, and ext4 recovered at the next start. `krun-autostart` now keeps running and stops the VM on
SIGTERM, which took 2 s. Tested with `launchctl bootout`, not with a real logout or shutdown.

**Power cut after an update:** a VM killed right after `install.sh` came up without its guest agent in 6 of 6 tries, three
of them with 1.1.5, because files were only half written. `install.sh` now ends with a `sync`; the one try after that
started normally. The failure did not come back in five later updates to 1.1.5 in fresh VMs, so what triggers it is open.

**Trim:** Colima ran `fstrim -a` at every start next to Docker, 4.3 s on a large data disk. That is gone, and the daily timer
now includes the data disk, which Ubuntu's unit leaves out. The gain at the start is not measured.

**Tried and dropped:** MTU 65520 for uploads, 425 instead of 401 MB/s, and 561 with a Docker network of the same MTU.

**Release 1.1.6 with the method of round 32:** throw-away VM with 11 CPUs and 16 GB, AC power, medians (range),
`results/round41/daily.csv`. The Mac was in light use, with a browser and the daily VM running. Round 32 ran on battery and
published the port on 127.0.0.1, so it compares with the SSH column. OrbStack was not measured again.

| test | 1.1.6, all addresses | 1.1.6, 127.0.0.1 (SSH) | round 32 | OrbStack, round 32 |
|---|---|---|---|---|
| new HTTP connection, p50, 5 runs | 0.73 ms (0.72-0.74) | 0.89 ms (0.88-0.94) | 0.87 ms | 0.57 ms |
| HTTP keep-alive, 16 connections, 5 runs | 43.4k (41.8-45.1k) | 33.2k (31.7-34.5k) | 33.3k | 69.3k |
| download of 1 GiB, MB/s, 5 runs | 3505 (2850-3743) | 1874 (1555-1985) | 1783 | 5961 |

| test | 1.1.6 | round 32 | OrbStack, round 32 |
|---|---|---|---|
| start until `docker run` works, 5 runs | 4.88 s (4.44-5.54) | 4.54 s | 0.65 s |
| idle CPU, one idle container, 3 x 60 s | 1.33 % (1.28-1.91) | 2.22 % | 0.58 % |

The start did not get faster. The load average was 5 to 7 during that test, so it is not clear whether it got slower.

## Round 42: writes with fsync (2027-01-02)

Branch `lab/round42` of libkrun and the guest module `guest/krun-idle`. Throw-away VM with 11 CPUs and 8 GB,
`results/round42`.

**Cause.** A vCPU that waits for the disk sleeps, and waking it takes macOS longer than the write itself. With a vCPU kept
awake by hand, single 4 KiB writes with O_DIRECT went from 34.6k to 103k per second. Round 22 had found no gain from leaving
out the host's fsync, and that is right as long as the vCPUs sleep: both changes are needed together.

**Changes.**

- `krun_idle`, a cpuidle driver: while a task waits for the disk, and for 1 ms after, a vCPU polls for up to 50 µs before it
  sleeps. Polling before every sleep was as fast here but cost 17 to 21 % of the HTTP requests.
- A FLUSH of the guest no longer waits for the host's fsync. A thread syncs the image one second later, with F_FULLFSYNC,
  which also empties the cache of the SSD; before, nothing did. `krun-disk-sync on` brings the waiting back.

Medians, one fio thread with 4 KiB random writes and fsync after each, MariaDB importing a dump of 20,000 single INSERTs, nginx
with 16 connections. "Before" is the new build with both changes switched off on battery, and release 1.1.6 with the
module switched off on AC power. The AC runs used a prototype that never synced and are to be read as such.

| | before | module only | both |
|---|---|---|---|
| AC: fio, IOPS | 16.3k | 18.6k | **34.3k** |
| AC: MariaDB import | 1.58 s | 1.42 s | **0.89 s** |
| AC: HTTP, req/s | 46.0k | 46.8k | 47.3k |
| AC, 11 busy loops on the Mac: fio, IOPS | 9.5k | 13.7k | **27.2k** |
| AC, 11 busy loops on the Mac: MariaDB import | 2.74 s | 1.61 s | **1.15 s** |
| battery, low power mode: fio, IOPS | 13.8k | 16.1k | **25.0k** |
| battery, low power mode: MariaDB import | 1.90 s | 1.87 s | **1.44 s** |
| battery, low power mode: HTTP, req/s | 27.8k | 28.0k | 28.5k |

OrbStack 2.3.2 did 2.8k IOPS (2.5-3.3k, three runs of 6 s, AC power) in the same fio test, with 342 µs per fsync. It uses btrfs, and
it may wait for the SSD, which we no longer do.

**Energy**, battery with low power mode, as macOS bills it to the VM's process (`ri_energy_nj`, without SSD and display):

| | before | module only | both |
|---|---|---|---|
| idle, CPU time in 30 s (2, 1 and 2 runs) | 0.64 s | 0.61 s | 0.67 s |
| one MariaDB import | 4.0 J | 6.5 J | 5.6 J |
| 40,000 writes with fsync (2, 1 and 2 runs) | 5.4 J | 7.7 J | 5.3 J |

So writing costs more CPU and about 40 % more energy per import, and idling costs nothing that can be measured. The import
with both changes and the final delay of one second took 1.24 s and 4.9 J in three runs. With `krun-disk-sync on` the module
polls for longer than it helps on battery; that combination is for safety, not for battery life.

**Delay of the sync.** 1 s and 5 s gave the same speed next to a second writer with 200 MB/s (20.0-21.8k and 20.4-22.3k IOPS).
The longest single fsync was 93 to 353 ms and 105 to 223 ms, and 163 to 768 ms when every FLUSH waits. One run with 5 s on
its own had one of 699 ms.

**Stability.**

- 20 minutes with a delay of 5 s and 9 minutes with 1 s, on battery: imports with row counts, unpacking 4,000 files into a
  volume and a bind mount with checksums, HTTP, starting containers. No error and nothing in the kernel log. fio with checksums
  ran correctly only in the second part (232 rounds); in the first, my script let two jobs write to one file.
- 18 times SIGKILL for the VM while it wrote, 5 of them with the prototype: none of the acknowledged files was missing, the
  tables were fine, `e2fsck` found nothing afterwards.
- **Not tested:** a crash of macOS or a power cut. ext4 relies on the order of writes around a FLUSH, and the host no longer
  keeps it between two syncs. In the worst case the file system with all volumes and images is damaged.
