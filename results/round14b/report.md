# Round 14b report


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
