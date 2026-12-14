# Guest kernel: what Docker VMM patched, and which kernel the Colima guest should run

Status: research and design only. Nothing here is built. Companion to
[host-notifications.md](host-notifications.md).

Evidence was gathered read-only on 2026-12-13 from Docker Desktop 4.102.0 (build 247973, engine
`docker-vmm`): the shipped kernel image
`/Applications/Docker.app/Contents/Resources/linuxkit/kernel`, the host library `libsailor.dylib`
next to it, and a throwaway `docker run --rm --privileged --pid=host alpine` in the running guest.
Strings from the binaries are in the lab scratchpad, not in this repo.

## 1. What Docker changed in its guest kernel

Kernel `7.0.14-linuxkit`, built with Alpine gcc 15.2 on 2026-11-16, PREEMPT_LAZY, HZ=1000,
`CONFIG_PARAVIRT_SPINLOCKS=y`. FUSE and virtiofs are built in (`CONFIG_FUSE_FS=y`,
`CONFIG_VIRTIO_FS=y`, `CONFIG_FUSE_PASSTHROUGH=y`, `CONFIG_FUSE_IO_URING=y`).

Checked against mainline (`torvalds/linux` tags `v7.0` and `master` = v7.4-rc6):

| Seen in the Docker guest | In mainline? | Evidence |
| --- | --- | --- |
| `fuse.enable_uring` parameter | yes (`fs/fuse/dev_uring.c`) | not a Docker change |
| `fuse.inval_wq` parameter | yes (`fs/fuse/dir.c`, v7.0) | not a Docker change |
| `virtiofs.poll_us`, set to `200` on the kernel command line | **no**: mainline `virtio_fs.c` has no module parameters at all | string `virtiofs.poll_us` in the kernel; `/proc/cmdline` |
| virtiofs mount options `ignore_atime`, `no_xattr` (on `/host_mnt`) | **no**: mainline virtiofs only parses `dax` plus the generic FUSE options | `/proc/mounts`; option table in the kernel next to `negative_dentry_timeout`, `entry_timeout`, `attr_timeout`, `no_flush`, `trace_rpc`, `keep_cache`, `writeback_cache` |
| A **notification virtqueue** | **no**: mainline `include/uapi/linux/virtio_fs.h` has no `notify_buf_size` and no feature bits | `/sys/fs/virtiofs/7/mqs/1/name = notification`; kernel strings `virtio-fs: device supports notification. Notification_buf_size=%u`, `virtio_fs_notify_dispatch_work`, `virtio_fs_cache_invalidation_work`, struct field `notify_buf_size` in `virtio_fs_config` (the message text matches Vivek Goyal's unmerged 2019–2021 series) |
| Multiqueue | yes (mainline since 6.11) | 11 request queues, one per vCPU, plus `hiprio` and `notification` |
| A hypercall (HVC) path for virtio-fs requests | **no** | kernel strings `HVC endpoint=%llu generation=%llu caps=%#llx`, `HVC completion=direct queue_accounting=0`, `HVC foreground opcodes=31 expanded=1`, `completion threaded_callbacks=%u inline_requests=%u`; fields `sailor_hvc_endpoint/_generation/_caps` in `struct virtio_device`; host side: `restoring virtio-fs HVC endpoint state` in `libsailor.dylib` |
| Extra fusectl file `invalidate-entry` | **no** (mainline `control.c` creates `waiting`, `abort`, `max_background`, `congestion_threshold`) | `/sys/fs/fuse/connections/43/invalidate-entry` |
| Path-walk and Unix-socket hooks | **no** | `sailor_walk_proof_record/_take` in namei, `sailor_fuse_ilookup`, `sailor_fuse_virtiofs_nodeid`, `sailor_uds_connect`, `CONFIG_SAILOR_UDS_FORWARD=y`, cmdline `uds.forward_vsock_port=4424 uds.reverse_vsock_port=4427` |
| Paravirtual spinlocks, shared metrics page | **no** | `sailor,pv-spinlocks`, `CONFIG_SAILOR_METRICS=y`, `sailor_metrics_gpa=` on cmdline |
| Out-of-tree modules | n/a | `/proc/modules`: `fakeowner`, `selfowner`, `shiftfs`, `grpcfuse`, `rosetta` (all flagged `O`) |

The virtio-fs device advertises device feature bits 1 and 20 (plus INDIRECT_DESC, EVENT_IDX,
VERSION_1). Mainline defines no virtio-fs feature bits, so both are Docker's.

### The host side confirms the notification path

`libsailor.dylib` (Rust, built from `docker/pinata/.../external-deps/sailor`) contains
`crates/devices/virtio-fs/src/notifier.rs` with log lines `INVAL_ENTRY parent= name= path=`,
`INVAL_INODE ino=`, `invalidated entries under path`, `overflow sweep complete`,
`unexpected watch lost; caching may not be disabled`, `waiting for notification buffer`, and a
per-share policy seeded from a `.sailorignore` file (`crates/vm/src/common/fs_policy_seed.rs`).
It also reads `SAILOR_HALT_POLL_US` (host-side vCPU halt polling).

So Docker VMM does exactly what host-notifications.md proposes, plus two latency features we had
listed as ideas: guest-side polling (`poll_us=200`) and a request path that skips the virtqueue
kick + interrupt (HVC with direct completion). Ownership display is handled by the out-of-tree
`fakeowner` module, which explains why Docker shows per-user owners immediately.

Docker Desktop still ships `libkrun.dylib` 1.14.0 (with virglrenderer) next to `libsailor.dylib`;
what it is used for now was not checked.

### Source availability

Not found. `linuxkit/linuxkit` has kernel trees up to `6.18.x` and none of these patches;
Docker Hub `docker/for-desktop-kernel` stops at 6.4.2 (2023); GitHub code search over the
`docker` and `linuxkit` orgs finds no `poll_us`, `notify_buf_size` or `ignore_atime`. A Docker
forum thread asking for kernel provenance got "no documentation". Docker Desktop points to
*About → Acknowledgements* for licences. `componentsVersion.json` lists
`"linuxVersion": "Ubuntu-7.0.0-33.33"`, which may mean the tree is based on Ubuntu's 7.0 kernel;
unverified. The kernel is GPL-2.0, so the source can be requested from Docker; the host side
(`libsailor`) is proprietary.

## 2. ArcBox: an open patch for the same latency problem

[arcboxlabs/kernel PR #17](https://github.com/arcboxlabs/kernel/pull/17), merged 2026-07-31,
adds `patches/fuse-spin-wait.patch` (78 lines) to their guest kernel (base 6.18.38, Apple VZ
host, 18 vCPU).

- What: `request_wait_answer()` in `fs/fuse/dev.c` spins on `FR_FINISHED` for up to 40 µs
  before sleeping, breaking out on `need_resched()`. Only for non-`/dev/fuse` transports
  (virtio-fs) and not for READ, WRITE, FLUSH, FSYNC, FSYNCDIR, COPY_FILE_RANGE, SETLKW.
- Why: on arm64 guests every wakeup is a reschedule IPI (no `TIF_POLLING_NRFLAG`), so each
  synchronous FUSE call pays the device IRQ trap, an IPI trap and two context switches.
- Measured: metadata stat 31.8k → 50.3k ops/s (+58 %), negative lookup +40 %,
  create/delete +28 %, sequential read −3.5 % (noise). An ungated spin cost −54 % sequential read.
- Licence: the repo has no licence file; a patch to `fs/fuse` is GPL-2.0 by derivation.
- Relation to Docker: same idea, different place. ArcBox spins in FUSE core (`dev.c`, built in
  everywhere). Docker's knob is a `virtiofs` module parameter, so its polling lives in
  `virtio_fs.c` (most likely polling the virtqueue for the completion); the exact mechanism is
  not visible without source.

ArcBox also carries `drivers/arcbox_hvc_blk.c`, a hypercall-based block driver: the same
direction as Docker's HVC transport.

## 3. Kernels available for the Colima guest (Ubuntu 24.04 "noble")

From the Launchpad API, 2026-12-13:

| Package | Version | Pocket |
| --- | --- | --- |
| `linux-generic` (GA) | 6.8.0-155 | Updates (Colima image ships 6.8.0-117) |
| `linux-generic-hwe-24.04` via `linux-meta-hwe-6.17` | 6.17.0-42 | Updates |
| `linux-meta-hwe-7.0` | 7.0.0-44.44~24.04.1 | Updates |
| Mainline PPA (`kernel.ubuntu.com/mainline`) | up to v7.4-rc6 | unsigned test builds |

A stock 7.0 already gives multiqueue virtio-fs (needs libkrun to offer more than one request
queue), FUSE over io_uring, `inval_wq`, and the same base Docker uses. Notifications, polling and
HVC are not in any stock kernel.

## 4. How to get patches into the Colima guest

Two building blocks, independent of each other:

**A. Newer stock kernel (no patches).** Colima's `provision:` (mode `system`) runs
`apt-get install -y linux-generic-hwe-24.04` (or the 7.0 HWE meta once it is the default HWE),
then the VM is restarted once. The guest boots through EFI → GRUB from the root disk, so GRUB
picks the newest kernel; no change to Lima, krunkit or the image. The root disk survives
`colima stop/start`, not `colima delete`, so the provision step must stay idempotent.

**B. Patched kernel.** Ubuntu builds FUSE into the kernel (`CONFIG_FUSE_FS=y`) and virtiofs as a
module (`CONFIG_VIRTIO_FS=m`, verified on 6.8; assumed for 7.0). That decides what can ship as a
module:

| Change | Lives in | Out-of-tree module (DKMS) possible? |
| --- | --- | --- |
| virtqueue polling like `virtiofs.poll_us` | `virtio_fs.c` | yes: rebuild `virtiofs.ko` from the matching Ubuntu source + patch, install to `/lib/modules/$(uname -r)/updates/` (DKMS does this; `depmod` prefers `updates/`) |
| notification queue receive side | `virtio_fs.c` + calls into FUSE core (`fuse_notify` paths are not exported) | only with the `fuse_dev_operations` write trick from host-notifications.md (prototype A); a clean version needs a full kernel |
| ArcBox spin-wait | `fs/fuse/dev.c` (built in) | no: full kernel |
| HVC request path | virtio core + `virtio_fs.c` + host | no, and needs a matching host side in libkrun |

A full kernel means building `.deb` packages from Ubuntu's `linux-hwe-7.0` source with our patch
series (`debian/rules binary-generic`, or `make bindeb-pkg` from a mainline tag with Ubuntu's
config), in an arm64 Linux container (Docker Desktop or the krun VM; on 11 cores roughly
30–60 min, unmeasured). The `.deb`s are installed by the provision script like in A. Hosting
them (GitHub release or a small apt repo) and rebuilding on every Ubuntu security update is the
ongoing cost; an out-of-tree module via DKMS rebuilds itself on kernel updates but breaks when the
internal FUSE structures change.

## 5. Recommended path

1. **Stock HWE 7.0 in the Colima guest** (½ day): provision script, measure micro/bench-fs/
   lando-bench against 6.8. Prerequisite for multiqueue; check that nothing in Colima depends on
   6.8.
2. **Multiqueue in libkrun** (part of the latency work): offer N request queues, one worker per
   queue; measure with PHP-FPM workers and parallel `grep`.
3. **Polling as a DKMS `virtiofs.ko`** (2–3 days): port the ArcBox idea into `virtio_fs.c` (poll
   the request virtqueue for a bounded time after the kick for metadata opcodes) so it stays a
   module; compare with host-side polling from the libkrun work. If it must live in `dev.c`, go
   to step 5.
4. **Notifications, prototype A** from host-notifications.md, now with evidence that Docker VMM
   ships the same design (notification queue + FSEvents-style watcher + ignore file).
5. **Own kernel build** (1–2 weeks to set up, then maintenance per security update) once two or
   more patches need FUSE core: ArcBox spin-wait, clean notification queue, later an HVC path.
   Only then consider proposing the notification queue upstream again with Red Hat.

LinuxKit itself is not the goal: it is Docker's build system for a minimal kernel and an
immutable OS image, and its public tree does not contain the patches that matter. The Colima guest
is a normal Ubuntu with apt, cloud-init and systemd, so staying on Ubuntu kernels keeps security
updates and packaging for free.

## Open questions

- Where is the source of Docker's 7.0.14-linuxkit kernel? A GPL source request to Docker would
  settle how `poll_us`, the HVC path and the notification queue are implemented.
- What do virtio-fs feature bits 1 and 20 mean in Docker's device?
- Is `CONFIG_VIRTIO_FS=m` still true for Ubuntu's 7.0 HWE kernel?
- Does Colima or Lima rely on anything 6.8-specific in the guest (cloud-init, virtiofs mount
  units, Rosetta is not used with krunkit)?
- How much of ArcBox's +58 % carries over to libkrun on Hypervisor.framework, where the host side
  latency differs from Apple VZ?

## Sources

- Mainline: <https://github.com/torvalds/linux/blob/v7.0/fs/fuse/virtio_fs.c>,
  <https://github.com/torvalds/linux/blob/master/fs/fuse/control.c>,
  <https://github.com/torvalds/linux/blob/master/include/uapi/linux/virtio_fs.h>
- ArcBox: <https://github.com/arcboxlabs/kernel/pull/17>,
  <https://github.com/arcboxlabs/kernel/blob/master/patches/fuse-spin-wait.patch>
- LinuxKit kernels: <https://github.com/linuxkit/linuxkit/tree/master/kernel>
- Docker kernel images: <https://hub.docker.com/r/docker/for-desktop-kernel/tags>
- Docker forum, kernel provenance:
  <https://forums.docker.com/t/kernel-provenance-and-runtime-identification-docker-desktop-4-91-0/152585>
- Ubuntu kernels: Launchpad API `getPublishedSources` for `linux-meta`, `linux-meta-hwe-6.17`,
  `linux-meta-hwe-7.0` in noble; <https://kernel.ubuntu.com/mainline/>
