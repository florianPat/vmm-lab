# Round 14 plan: DAX, network, vCPU layer, block flush, Docker API socket

Read-only research (code reading in the pinned sources, upstream commits, public docs). Nothing was built or run.
State read: libkrun `lab/round12` (a3584814, v1.19.8 + 50), krunkit `v1.3.2` (bundle pin a096d4aa; the lab VM runs
Homebrew krunkit 1.3.2 through `notify-bin/krunkit`), Lima/Colima `lab/all-fixes`, gvisor-tap-vsock v0.9.1 (Lima's
go.mod), guest module `guest/virtiofs-poll` d2bb2a7, Ubuntu 7.0.0-44 guest. `$lab` = `~/projects/vmm-lab`.

All test plans assume: the running benchmark has finished, the Mac is on AC, one engine at a time, helpers from
`bench/round14-lib.sh` (`krun_up`, `krun_down`, `vmm_up`, `vmm_down`, `kdocker`, `vdocker`, `kssh`, `power_check`).
Every variant is reverted before the next one; results go to `results/round14/<topic>.csv` as `label,test,value`.

## Ranking: gain against maintenance cost

| # | Idea | Expected gain | What it adds to maintain | Survives upstream updates | Can break for users | Tonight |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | N1 krunkit `offloading=true` on the user-v2 NIC | guest→host TCP several × (krunkit docs: 2.6 → 20 Gbit/s with gvproxy); host→guest unchanged | one line in our krunkit wrapper (`install/files/krunkit`, `notify-bin/krunkit`); could go upstream as a Lima krunkit-driver default | yes: krunkit option, no fork code | networking entirely if gvproxy mishandled super-frames (visible at once); ~64 MiB more guest RAM for RX buffers | yes, wrapper only |
| 2 | S1 Lima gRPC port forwarder (docker.sock + published ports over vsock instead of SSH over gvproxy) | lower per-call latency of every docker/lando call and of HTTP to published ports; higher port-forward throughput | none: Colima option `portForwarder: grpc`, upstream code | yes | the reason Colima still defaults to `ssh`: gRPC forwarder bugs in the past (stalled/reset long connections); reverse forwards stay on SSH | yes, config only. Last in priority by request, but cheapest |
| 3 | V2 fewer vCPUs (5 = P-core count, 8) | unknown; less wakeup fan-out and fewer vCPU threads on E-cores; may lose on parallel builds | none: `cpu:` in colima.yaml | yes | slower parallel workloads (composer, webpack, phpunit -p) | yes, config only |
| 4 | N2 user-v2 MTU 65520 (with N1) | host→guest throughput (Mac→container, host.docker.internal replies, downloads) maybe 2–4×; internet pulls stay link-bound | small Lima patch: pass `--mtu` from networks.yaml to `limactl usernet` (~15 lines, upstreamable); optional docker daemon MTU in colima.yaml | patch must be carried until upstream takes it | the `vz` profile shares the `user-v2` network: a VZ NIC at MTU 1500 would get a 65520 DHCP lease; container networks stay 1500 unless the daemon MTU changes | yes, by starting `limactl usernet` by hand (no build) |
| 5 | V1 halt polling (`KRUN_HALT_POLL_US`) for cross-vCPU wakeups | lower IPI/futex/pipe wake latency; costs idle CPU and E-core share (round 8) | already in the fork (lab-only); a version that keeps the in-kernel GIC would be new HVF code | lab code we already carry | idle power; E-core oversubscription collapse (round 8) | yes, env only (measurement) |
| 6 | B1 virtio-blk: poll window + FLUSH coalescing in the block worker | DB single-insert / fsync latency (gap 1.81 s vs 1.03 s; fio 11.7k vs 35.5k IOPS) | libkrun patch (~80 lines in `virtio/block/worker.rs`), upstreamable | carried in the fork | nothing for data safety (still one fsync per batch after the writes it covers); idle CPU if polling | no: needs a build. Sketch only |
| 7 | B0 krunkit `sync=none` | closes most of the DB gap (likely what Docker VMM effectively does) | krunkit built from `main` (9e39476 is after v1.3.2) + wrapper arg | upstream option | **data loss** in named volumes on a Mac crash or power loss | no: needs krunkit from main. Measure only, never default |
| 8 | V3 guest THP `always` | small, CPU/memory-heavy PHP/node | one provision line (sysfs write at boot) | yes | memory bloat in the guest, more work for free page reporting | yes, runtime sysfs |
| 9 | D1 DAX window for the bind mount | ≤ 0 for PHP/node trees (see below); possible less double caching and faster big-file cold reads | libkrun: cherry-pick of an upstream fix + 3-line env knob; nothing in the guest | cherry-pick disappears on rebase onto upstream ≥ Dec 2026 | host truncate of a file the guest has mapped (untested on HVF: krunkit crash or guest fault); window thrash with many small files | no: needs a libkrun build |
| 10 | N5 end-to-end GSO (virtio-net header through to gvproxy) | both directions near TSO speed | gvisor-tap-vsock (no vnet-header support in v0.9.1) + libkrun `ac11b89e` + krunkit + Lima: four components | only if upstreamed everywhere | – | backlog |
| – | TSI instead of virtio-net; socket_vmnet / vmnet | – | – | – | TSI needs libkrunfw kernel patches, has no bridges/iptables/inbound ports: breaks Docker networking. vmnet needs root (sudo-installed helper) | not feasible / out of scope |
| – | Direct kernel boot (skip EFI/GRUB) | – | – | – | – | backlog |

## 1. DAX for the virtio-fs bind mount

### What exists

- libkrun has the whole DAX path on macOS:
  - `ShmManager` (`src/vmm/src/device_manager/shm.rs`) carves one window per fs device above RAM
    (`shm_start_addr` = next 1 GiB boundary after RAM, `src/arch/src/aarch64/mod.rs:62`). On lab/round12 the windows are
    added to `arch_mem_regions` (`builder.rs:1582`), so they are anonymous guest memory mapped with `hv_vm_map` at boot.
    Upstream `2a128477` (Dec 2026, not in lab) isolates SHM from guest memory.
  - The MMIO transport reports the region through the virtio-mmio SHM registers (`mmio.rs:411`, offsets 0xb0–0xbc).
  - `server.rs:151` dispatches SETUPMAPPING/REMOVEMAPPING when the device has a region; `macos/passthrough.rs:3108`
    opens the inode, `mmap(MAP_SHARED)` on the host and sends `GpuAddMapping` to the VMM worker thread, which calls
    `hv_vm_unmap` + `hv_vm_map` (`macos/vstate.rs:194`). REMOVEMAPPING does `hv_vm_unmap` + `munmap`, leaving a hole.
  - INIT replies `map_alignment: 0` (`server.rs:940`), so the guest uses its 2 MiB `FUSE_DAX_SZ` ranges; offsets and
    lengths are 2 MiB multiples and so meet the 16 KiB host page alignment. `HAS_INODE_DAX`/`FUSE_ATTR_DAX` are not
    set, so `dax=inode` behaves like `never`: test `dax=always` only.
  - The inline serving path already excludes SETUPMAPPING/REMOVEMAPPING (`fs/worker.rs:206`), and the guest module
    does not poll for DAX mapping requests (README, round 3), so the poll/inline work does not interact.
- **Blocker 1, window size:** `krun_add_virtiofs4(..., shm_size, ...)` takes a size, but krunkit 1.3.2 always passes 0
  (`krunkit/src/virtio.rs:701`), Lima's driver has no DAX option, and only `krun_set_root` defaults to 512 MiB.
- **Blocker 2, read mappings:** lab/round12 opens the file `O_RDONLY` for a read-only mapping. Upstream `6c7b5d4a`
  (Dec 2026, "map read-only DAX windows HVF accepts") found that HVF refuses `hv_vm_map` of a `MAP_SHARED` mapping of
  an `O_RDONLY` file (0xfae94001 for R/RX/RW/RWX on macOS 27.2). Without it every DAX read fails with EINVAL, i.e.
  EIO in the guest. The fix opens `O_RDWR` and falls back to `MAP_PRIVATE` for files the host may not write.
- Guest: the patched module still has all DAX code (`virtio_fs_setup_dax`, `dax=` mount parameter, `alloc_dax`,
  `devm_memremap_pages`), and the kernel has `CONFIG_FUSE_DAX=y`.

### Coherency and limits

- Host edits under a mapping: the host mapping is `MAP_SHARED` on the same unified buffer cache, so content written by
  the host is visible to guest loads at once. That is *better* coherency than the page cache path. File size still
  comes from attributes (notify/INVAL_INODE as today).
- Atomic save (rename over): the guest keeps the old inode's mapping until it looks the name up again, as today.
- **Host truncate below a guest mapping:** the guest may touch a page past the new EOF. On the host that would be
  SIGBUS; under HVF the stage-2 fault probably comes back as a data abort exit that libkrun treats as MMIO to an
  unknown address. Unknown, test it explicitly (step 5).
- Notify interaction: `fuse_reverse_inval_inode` on a DAX inode runs `invalidate_inode_pages2_range`, which tries to
  drop DAX entries and returns -EBUSY for entries mapped by user space. Harmless, but watch dmesg. INC_EPOCH only
  touches dentries.
- Cost per mapping: open (~12 µs) + mmap + a channel round trip to the VMM worker thread + `hv_vm_unmap` +
  `hv_vm_map`, served on an fs worker (not inline). That is more than one READ of a small file.
- Granularity: one 2 MiB range per file at least. A 4 GiB window holds 2048 files before the guest starts
  reclaiming ranges (it reclaims below 20 % free), and a PHP vendor tree has 20k+ files, so many-small-file reads
  thrash the window.
- Number of mappings: 2048 host vm_map entries for 4 GiB is fine. IPA size: 8 GiB RAM + 16 GiB window fits easily.
- Earlier finding (README, "DAX"): once warm, the workloads send no READ (KEEP_CACHE), so DAX saves nothing there.

### Verdict

Not possible with env/flag/mount changes alone. With a small libkrun change (below) it can be tested, but the
expected gain for PHP/node trees is zero or negative. What DAX could buy: no double caching (guest page cache plus
host UBC) and faster cold reads of large files. Effort: 1 h build + 1 h test. Priority: low.

Minimal lab diff (branch `lab/round14-dax` off lab/round12):
1. `git cherry-pick 2c7689f8 6c7b5d4a` (errno constants, then the read-only mapping fix).
2. In `krun_add_virtiofs4` (`src/libkrun/src/lib.rs`), before `shm_size` is used:
   ```rust
   // lab: KRUN_FS_DAX_MB gives every virtio-fs device a DAX window of that size
   let shm_size = std::env::var("KRUN_FS_DAX_MB").ok().and_then(|v| v.parse::<u64>().ok()).map_or(shm_size, |mb| mb << 20);
   ```
No krunkit, Lima or guest change. Product version would be a krunkit `dax=<MiB>` virtio-fs option instead.

Maintenance and downsides: the cherry-pick goes away when the fork rebases onto upstream; the knob is 3 lines.
Users: a crash risk on host truncation until step 5 is clean; more host vm_map churn.

### Test plan (after the build)

1. Build and stage: README build command on `lab/round14-dax`, `cargo test -p krun-devices --lib`,
   `bench/stage-lib.sh`. Keep the round 12 dylib for revert (`results/round12/backup/` or copy `lib/libkrun.1.dylib`
   to `results/round14/backup/libkrun-r12.dylib` first).
2. Start: `KRUN_FS_DAX_MB=4096 krun_up dax` (krun_up keeps the bundle settings and passes the environment on).
   Check the window: `kssh sudo grep -i virtio /proc/iomem`.
3. Remount the Lima home share with DAX on the same device, so notify and every script path stay as they are:
   ```sh
   kssh 'grep virtiofs /proc/mounts'                       # note tag, mount point, options
   kssh 'sudo systemctl stop docker docker.socket containerd'
   kssh 'sudo umount <mnt> && sudo mount -t virtiofs <tag> <mnt> -o <same options>,dax=always'
   kssh 'sudo systemctl restart krun-notify-agent; sudo systemctl start containerd docker'
   kssh 'dmesg | tail -20; grep virtiofs /proc/mounts'      # expect dax=always, no errors
   ```
   The "off" leg is the same device remounted with `dax=never` (same window, no mappings), so it isolates DAX.
4. Correctness (each with dax=always, then dax=never):
   - `bench/correctness.sh` → `results/round14/dax-correctness-{on,off}.txt`, diff against round 11.
   - Host edit while mapped: `bench/round7-hold.sh colima-krun notify r14-dax-{on,off}` (holdprobe mmaps 8 files while
     the host changes, grows, **truncates** and renames them). Pass = same holder log as dax=never, no krunkit exit,
     no `error` in `~/.colima/_lima/colima-krun/krunkit.log` (`Error requesting HVF`, `Error unmapping DAX window`).
   - Notify probe: `tools/probe.py colima-krun $lab/inotify-test/probe 60 r14-dax-on`.
5. Truncate trap, one shot: in a container, mmap a 4 MiB file from the share and read it in a loop
   (`holdprobe-linux-arm64` or `python3 -c 'import mmap,time; f=open("/m/big","rb"); m=mmap.mmap(f.fileno(),0,prot=mmap.PROT_READ)
   ...'`) while the host runs `truncate -s 0` on it. Record what happens: SIGBUS in the container (fine), garbage
   (bad), krunkit panic or vCPU hang (blocker).
6. Read microbench, 3 runs each, on and off:
   - `bench/micro.sh` row `open_read_bind_20k` (OPEN/RELEASE dominate; expect no change).
   - Cold small files: `kssh "sudo sh -c 'echo 3 >/proc/sys/vm/drop_caches'; time (find $lab/app/vendor -name '*.php' | head -20000 | xargs cat >/dev/null)"`;
     also count `dmesg` reclaim messages, and repeat once with `KRUN_FS_DAX_MB=16384`.
   - Big file: 1 GiB file on the share, cold `dd of=/dev/null bs=1M` and warm second pass.
   - `bench/bench-fs.sh colima-krun r14-dax-{on,off}` row `php_like_stat_10k` (control: metadata only).
   - Memory: krunkit RSS (`ps -o rss= -p $(krun_pid)`) and guest `free -m` after the cold read.
7. Revert: `krun_down`, restore the round 12 dylib, `krun_up`; check `grep virtiofs /proc/mounts` shows no `dax`.

## 2. Network throughput

### Current path

Lima's krunkit driver passes `virtio-net,type=unixgram,fd=N,mac=…` (`lima/pkg/driver/krunkit/krunkit_darwin_arm64.go:143`):
a `SOCK_DGRAM` socketpair (`vz.PassFDToUnix`, buffers 1 MiB send / 4 MiB receive) to the shared `limactl usernet`
daemon (Colima's lima.yaml: `networks: - lima: user-v2`), which runs gvisor-tap-vsock v0.9.1 (gVisor netstack, MTU
1500, `--mtu` flag default 1500 and never passed by `recoincile.go`). krunkit sets no `offloading`, so libkrun
offers only MAC + VERSION_1: no checksum offload, no TSO. Every 1500-byte frame costs a `send`/`recv` on both sides plus
a gVisor packet pass. gvproxy's link endpoint claims `CapabilityRXChecksumOffload` (it does not verify incoming
checksums), reads datagrams into a 128 KiB buffer, and has no virtio-net header support.

Published ports and docker.sock: Colima sets `portForwarder: ssh` → `LIMA_SSH_PORT_FORWARDER=true`, so they run over
`ssh -L` to the guest sshd, which is reached through gvproxy's TCP forward (SSH over vsock needs systemd ≥ 256; the
Ubuntu 24.04 guest has 255). So Mac→container traffic is SSH-encrypted and goes through the same virtio-net/gvproxy path.

Docker VMM: Docker Desktop runs its own userspace network stack in the backend; its transport into the VM is not
documented. Treat it as a black-box baseline.

### Options

- **N1 `offloading=true`** (krunkit option; Homebrew krunkit 1.3.2 has it): libkrun advertises CSUM, GUEST_CSUM,
  GUEST/HOST_TSO4/6, UFO. The guest then hands 64 KiB TCP segments with partial checksums to libkrun, which strips the
  header and sends them as one datagram (SO_SNDBUF 65550). gVisor accepts them (no checksum check, buffer 128 KiB).
  In the other direction gvproxy still sends ≤ 1514-byte frames with full checksums. krunkit's docs
  (`docs/usage.md`, "Offloading Performance Implications") measured with gvproxy: offloading on 1.40 / 20.0 Gbit/s,
  off 1.47 / 2.58 Gbit/s (iperf3 / iperf3 -R). One direction gets ~8× faster, the other doesn't move. Change: wrapper only.
- **N2 MTU 65520** on the gvproxy side (DHCP sends the MTU option; netplan uses it). It only works together with N1:
  without GUEST_TSO the virtio-net driver posts 1518-byte RX buffers and cannot take bigger frames. gvproxy then sends
  64 KiB TCP segments, which should help host→guest. Traffic into containers: frames arrive as plain large IP packets
  (not GSO), so forwarding to a 1500-MTU docker bridge makes the guest send ICMP "fragmentation needed" back to gVisor,
  and PMTU discovery shrinks that flow again. Containers only benefit if their networks get a larger MTU too
  (`docker network create --opt com.docker.network.driver.mtu=65520`, or daemon.json `mtu` plus
  `default-network-opts`). Lima has no config for the user-v2 MTU: tonight by starting `limactl usernet` by hand, product
  by a Lima patch.
- **unixstream to gvproxy's QEMU socket** (`--listen-qemu` already exists): length-prefixed stream instead of
  datagrams, still one frame per write and no header. Not expected to help; skip unless N1/N2 disappoint.
- **N5 end-to-end GSO**: upstream libkrun `ac11b89e` (Nov 2026, not in lab) adds `KRUN_NET_FLAGS_VNET_HDR` to keep the
  12-byte header on the socket and reports 1.6–1.9 → 7.4–8.9 Gbit/s guest→host with a header-aware gVisor proxy.
  gvisor-tap-vsock v0.9.1 cannot parse the header, so this needs changes in four components. Backlog.
- **TSI**: libkrun's transparent socket impersonation needs the TSI patches of libkrunfw's kernel (not in Ubuntu's),
  krunkit has no switch for it, and it intercepts guest sockets: no bridges, iptables, inbound ports or ICMP, which
  breaks Docker networking. Not feasible.
- **socket_vmnet / vmnet-helper**: root needed (sudo-installed daemon). Note only: krunkit docs show ~10 Gbit/s both
  ways with vmnet-helper and offloading off.

Config-only changes: N1 (our wrapper file), S1 (colima.yaml), a container network MTU (docker). N2 needs a Lima patch
for the product. The test needs no build.

### Test plan (no build)

Setup, per engine (`D=kdocker` or `D=vdocker`):
```sh
$D run -d --name r14srv -p 18090:80 nginx:1.27-alpine sh -c \
  'head -c 1073741824 /dev/zero > /usr/share/nginx/html/1g; exec nginx -g "daemon off;"'
# host sink for container→Mac (both engines reach host loopback through host.docker.internal)
python3 -c 'import socket,time
s=socket.socket(); s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1); s.bind(("127.0.0.1",15201)); s.listen(1)
while True:
    c,_=s.accept(); n=0; t=time.time()
    while (b:=c.recv(1<<20)): n+=len(b)
    print("%.2f" % (n*8/(time.time()-t)/1e9), flush=True); c.close()' > results/round14/net-sink-<label>.txt &
```
Tests, 3 runs each, Gbit/s or seconds:
- `mac_to_ctr`: `curl -s -o /dev/null -w '%{speed_download}\n' http://127.0.0.1:18090/1g` (Lima port forward → guest RX).
- `ctr_to_mac`: `$D run --rm python:3-alpine python3 -c 'import socket; s=socket.create_connection(("host.docker.internal",15201)); b=bytes(1<<20); [s.sendall(b) for _ in range(2048)]; s.close()'` (guest TX).
- `ctr_internet`: `$D run --rm curlimages/curl -s -o /dev/null -w '%{speed_download}\n' 'https://speed.cloudflare.com/__down?bytes=500000000'`;
  the same `curl` on the Mac gives the link ceiling.
- `pull`: `$D image rm -f node:22-bookworm; /usr/bin/time -p $D pull -q node:22-bookworm` (~400 MB compressed, 2 runs;
  Docker Hub anonymous limit 100 pulls/6 h).
- gvproxy CPU: `ps -o time= -p $(pgrep -f 'limactl usernet')` before/after each block; krunkit threads with
  `tools/threadcpu.py`.
- Optional: `brew install iperf3` (Mac) and `networkstatic/iperf3` (container) for `-P 4` and `-R`.

Variants, in order:
1. `net-base`: `krun_up net-base`, all tests. Record `ps -o args= -p $(cat ~/.colima/_lima/_networks/user-v2/*.pid)`
   (the usernet command line; check the actual pid file name in that directory) and `kssh ip -d link show eth0`.
2. `net-offload`: in `notify-bin/krunkit`, before `exec`:
   ```sh
   if [[ ${KRUN_NET_OFFLOAD:-} == 1 ]]; then
     for i in "${!args[@]}"; do [[ ${args[$i]} == virtio-net,* ]] && args[$i]+=",offloading=true"; done
   fi
   ```
   `KRUN_NET_OFFLOAD=1 krun_up net-offload`. Check: `ps eww -p $(krun_pid) | grep -o 'virtio-net[^ ]*'` shows
   `offloading=true`; `kssh ethtool -k eth0 | grep -E 'tcp-segmentation-offload|tx-checksumming'` shows on. Smoke:
   DNS (`$D run --rm alpine nslookup example.org`), `host.docker.internal`, the Lando app's HTTP through the proxy.
   All tests.
3. `net-offload-mtu`: `krun_down`; make sure no usernet daemon runs (`pgrep -f 'limactl usernet'`, the `vz` profile
   must be stopped since it shares the network); start the recorded command line with `--mtu 65520` appended:
   `LIMA_HOME=~/.colima/_lima nohup <recorded args> --mtu 65520 >results/round14/usernet-mtu.log 2>&1 &`
   (Lima's `recoincile.go` skips starting its own when the pid file names a live process). Then
   `KRUN_NET_OFFLOAD=1 krun_up net-offload-mtu`; check `kssh ip link show eth0` → mtu 65520 (else
   `kssh sudo ip link set eth0 mtu 65520`). All tests, plus `ctr_to_mac`/`mac_to_ctr` from containers on
   `$D network create --opt com.docker.network.driver.mtu=65520 r14big`.
4. `vmm`: `krun_down; vmm_up`, all tests with `vdocker`.
5. Revert: `krun_down`; `pkill -f 'limactl usernet'` (only the one started by hand); drop `KRUN_NET_OFFLOAD`; remove
   the `r14big` network; `krun_up net-revert`; check eth0 mtu 1500 and no `offloading` in the krunkit args.

## 3. vCPU / hypervisor layer

### What exists (libkrun lab/round12)

- Exits: `hvf/src/lib.rs` `run()`: `hv_vcpu_run`, then EXCEPTION (data abort = MMIO, sysreg trap, WFx, HVC/SMC) or
  VTIMER_ACTIVATED. `hvf_sync_vtimer` only reads CNTV_CTL while the vtimer is masked, so it is cheap.
- GIC: the in-kernel HVF GIC (`hv_gic_create`, macOS 15+, loaded with dlopen in `legacy/hvfgicv3.rs`) is the
  default. `KRUN_HALT_POLL_US>0` switches to the userspace GICv3, because only that lets the vCPU thread see pending
  interrupts while it polls (`da905651`). The default therefore sleeps on WFI.
- WFI: `EC_WFX_TRAP` → `WaitForEvent(Timeout)`. The vCPU thread blocks on a channel (`macos/vstate.rs` `wait_for_event`)
  until an interrupt or the vtimer deadline. Every wakeup of a halted vCPU (IPI, device IRQ, timer) is a macOS
  thread wakeup (~10–50 µs, more on E-cores).
- virtio kicks are MMIO exits; virtio-fs is already served inline/polled (round 9), virtio-net/blk are not.
- arm64 TLB shootdowns are broadcast TLBI in hardware, so no IPI exits there. IPIs are scheduler wakeups/reschedules.
- No PMU for the guest (no `perf stat` hardware counters); `perf bench` works.
- Stage-2 granule is 16 KiB (host). macOS has no user-space superpages on arm64, so libkrun cannot ask for 2 MiB
  stage-2 blocks. A 64 KiB guest kernel (`linux-generic-64k`) would change the stage-1 side, but it breaks 4 KiB
  assumptions (amd64 emulation via binfmt, some allocators): rejected.
- Upstream: QEMU's HVF platform-vGIC series drops vtimer syncing when the platform vGIC is used. libkrun already uses
  the platform GIC; nothing newer upstream in lab/round12..origin/main touches hvf/gic/vtimer.
- Round 6/7/8: halt polling helps latency but hurts when E-cores are oversubscribed; QoS classes changed nothing.

### Three ideas (measurement first)

- **V1 cross-vCPU wakeup latency.** Hypothesis: pipe/futex ping-pong across vCPUs is several × Docker VMM because each
  wake is a halted-vCPU thread wakeup. Measure; if confirmed, compare with `KRUN_HALT_POLL_US=50` (env only). The
  later fix would be halt polling that keeps the in-kernel GIC (pending state via `hv_gic` ICH/ICC register reads),
  i.e. new HVF code in the fork: medium maintenance, upstreamable. A guest-side alternative (arm64 cpuidle haltpoll)
  needs a kernel cmdline change (`cpuidle_haltpoll.force=1` or similar, if the 7.0 kernel has it for arm64): describe
  only, the cmdline stays `apparmor=0`.
- **V2 vCPU count vs host cores** (5 P + 6 E cores here). 11 vCPUs put vCPU threads on E-cores and spread wakeups.
  Compare 11 / 8 / 5. Config only, zero maintenance; the trade-off is parallel builds.
- **V3 guest THP** `always` vs Ubuntu's default `madvise` (runtime sysfs, not cmdline). Fewer stage-1 misses for big
  heaps (composer, node). Small expected gain; check what Docker VMM's guest uses first.

### Test plan (no build)

Probe image (same on both engines): `alpine:3` with `apk add -q perf python3 util-linux` (Alpine's perf runs
`perf bench` without matching kernel tools). In a container (`$D run --rm r14perf sh -c '…'`):
- `perf bench syscall basic` (control: no exits expected, should match Docker VMM).
- `perf bench sched pipe -l 200000`, once unpinned and once with `taskset -c 0` (same vCPU: no IPI). The difference
  between the two is the cross-vCPU wake cost.
- `perf bench futex wake -t 8`, `perf bench futex hash -t 8` (control: CPU only).
- Timer wake: `python3 -c 'import time; t=time.perf_counter(); [time.sleep(0.001) for _ in range(2000)]; print((time.perf_counter()-t)/2000*1e6-1000)'`
  (mean µs past 1 ms).
- CPU: `bench/round7-cpu.sh <ctx> <label>` (cpubench 1/11 threads, php loop, sysbench) once per variant.
- Kernel facts (once per engine): `grep -E 'CONFIG_HZ=|CONFIG_NO_HZ|CONFIG_PREEMPT|HALTPOLL|CONFIG_TRANSPARENT_HUGEPAGE_' /boot/config-$(uname -r)`
  via `kssh`; Docker VMM: `vdocker run --rm --privileged alpine sh -c 'zcat /proc/config.gz | grep -E …; cat /sys/kernel/mm/transparent_hugepage/enabled; cat /sys/devices/system/clocksource/clocksource0/current_clocksource'`.

Variants (3 runs each, `results/round14/vcpu.csv`):
1. `krun_up vcpu-base` (11 vCPU, halt poll 0, THP madvise).
2. `KRUN_HALT_POLL_US=50 krun_up vcpu-hpoll50`, also idle host CPU of krunkit over 120 s (`ps -o time=` delta).
3. `colima stop krun`; set `cpu: 8` in `~/.colima/krun/colima.yaml`; `krun_up vcpu-8`; then `cpu: 5` → `vcpu-5`. Add
   `bench/round9-read.sh krun r14-vcpu-N 1` (fs read path also runs on vCPUs). Revert `cpu: 11`, diff the file against
   `results/round12/backup/colima.yaml`.
4. `vcpu-thp`: base VM, `kssh "sudo sh -c 'echo always > /sys/kernel/mm/transparent_hugepage/enabled'"`; CPU tests +
   `AnonHugePages` from `/proc/meminfo`. A VM restart reverts it.
5. `vmm_up` → `vmm` rows.

## 4. DB fsync gap on named volumes (sketch)

Code path: Lima's driver passes `virtio-blk,path=…,format=raw` without `sync=`. Homebrew/bundle krunkit 1.3.2 has no
`sync=` option at all (added in krunkit `9e39476`, after v1.3.2). libkrun therefore uses `SyncMode::Relaxed` on macOS:
VIRTIO_BLK_F_FLUSH is offered, and `VIRTIO_BLK_T_FLUSH` → `diskfile.flush()` + `sync()` → imago `relaxed_sync` → plain
`fsync()` (not F_FULLFSYNC; `imago-0.2.6/src/file.rs:363`). The block device has one queue (256 entries) and one worker
thread (`virtio/block/worker.rs`): epoll on the queue eventfd, no polling, no inline serving, requests handled
strictly one after another with synchronous `preadv`/`pwritev`/`fsync`. An ext4 fsync in the guest sends journal
writes and FLUSH (virtio-blk has no FUA, so the guest emulates it with an extra flush), so each guest fsync costs
several kick → eventfd → worker wakeup → IRQ round trips plus one or two host fsyncs, all serialized.

Most promising:
1. **Poll window plus FLUSH coalescing in the block worker** (B1): after a batch, poll the avail ring for ~50 µs as
   the fs worker does, and answer all FLUSH requests found in one pass with a single `fsync` issued after the writes
   that precede them. Same durability, fewer wakeups and fsyncs. ~80 lines in the fork, upstreamable.
2. **`sync=none` to size the gap** (B0): needs krunkit from `main` plus a wrapper argument (`virtio-blk,…,sync=none`
   on the data disk only). Measure with `bench/round7-db.sh colima-krun r14-blk-none`. If it matches Docker VMM, the
   gap is fsync cost; if not, it is the wakeup path, and B1 is the right fix. Never a default (data loss on a crash).

## 5. Docker API socket path (last priority)

How it runs today: Colima writes `portForwards` rules `guestSocket: /var/run/docker.sock` → `hostSocket:
~/.colima/krun/docker.sock` and sets `LIMA_SSH_PORT_FORWARDER=true` (`colima/environment/vm/lima/lima.go:392`,
`portForwarder: ssh` in colima.yaml). Lima's hostagent then forwards every guest socket with `ssh -L` over the master
connection (`lima/pkg/hostagent/hostagent.go:619`). The SSH connection runs through gvproxy's TCP forward to the guest
sshd (no SSH over vsock on systemd 255). So each docker API connection is a new SSH channel: crypto plus
virtio-net/gvproxy. `lando php/composer/exec` opens several.

Non-SSH path: Lima `d5f50746` ("portfwd: support Unix socket forwarding over gRPC", upstream, in lab/all-fixes)
forwards unix-socket rules over the guest agent's gRPC tunnel when the SSH forwarder is off. For krunkit the guest
agent connection is a virtio-vsock port (`virtio-vsock,port=…,socketURL=<inst>/ga.sock,connect`), so the gRPC path
skips both SSH and gvproxy, and published TCP ports also move to gRPC. Config only: `portForwarder: grpc` in
`~/.colima/krun/colima.yaml` (Colima turns it into `LIMA_SSH_PORT_FORWARDER=false`). Reverse rules stay on SSH.

Maintenance and downsides: none in code. Colima's default is `ssh` because the gRPC forwarder had reliability issues
(long-lived or large transfers stalling/resetting in older Lima). Check large transfers (`mac_to_ctr` from section 2)
and a long `docker logs -f`/`docker attach` session.

Test plan (no build), krun ssh, krun grpc, Docker VMM:
- Transport only: `S=~/.colima/krun/docker.sock` (Docker VMM: `~/.docker/run/docker.sock`);
  `python3 - "$S" <<'EOF'` with a loop of 1000 `GET /_ping` over fresh `AF_UNIX` connections, reporting p50/p90 ms
  (or `for i in $(seq 1000); do curl -s --unix-socket "$S" http://d/_ping >/dev/null; done` under `time`).
- CLI: `time (for i in $(seq 100); do $D version >/dev/null; done)`, same for `$D ps`;
  `$D run -d --name r14x alpine sleep 600; time (for i in $(seq 50); do $D exec r14x true; done)`.
- Lando: `time (for i in $(seq 10); do bench/lando-on.sh <ctx> php -v >/dev/null; done)`.
- HTTP p50 to published ports: `bench/round7-http.sh <ctx> r14-<variant>` (round 8 showed the SSH forward in the
  host path).
- Variant grpc: `colima stop krun`; set `portForwarder: grpc`; `krun_up sock-grpc`; check
  `ps eww -p $(pgrep -f 'limactl hostagent.*colima-krun') | grep -o 'LIMA_SSH_PORT_FORWARDER=[a-z]*'` = false and no
  `ssh … -L …docker.sock` process (`pgrep -fl 'ssh.*docker.sock'`). Revert to `ssh`, diff colima.yaml against the
  round 12 backup.

## Backlog

- Direct kernel boot (skip EFI/GRUB): backlog.
- N5 end-to-end GSO through gvproxy; halt polling with the in-kernel GIC (V1 follow-up); B1 implementation.
