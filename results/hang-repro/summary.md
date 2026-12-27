# Docker hang under load (krunkit + usernet): reproduction and fix

Date: 2026-12-18. Throw-away profile in its own COLIMA_HOME (krunkit, virtiofs, 4 CPU, 4 GiB, Ubuntu 24.04 guest,
systemd 255), lab binaries and lab libkrun (pin 2416a2e3), `notify-bin/krunkit` wrapper as in the daily profile
(virtio-net `offloading=true`, `KRUN_BLK_POLL_US=50`).

## Recipe

```
source bench/krtest-env.sh
colima start $P --vm-type krunkit --mount-type virtiofs --cpu 4 --memory 4 --disk 30 --activate=false
(cd /tmp/www && python3 -m http.server -b 127.0.0.1 28090) &   # 1 GiB file "big" (mkfile -n 1g)
bench/hang-run.sh <name> abcde 600
```

Loads (bench/hang-load.sh): a) 4 parallel `docker exec` and 2 `docker run` streams of 2 GiB stdout each,
b) `ab -c 100` short connections to a published nginx port (ssh -L forward), c) container downloads from the Mac
(4 x 1 GiB), an internet download and DNS bursts of 400 lookups, d) `docker build --no-cache` with apk/pecl
downloads, e) guest CPU saturation (one busy loop per vCPU, like a coverage run). bench/hang-watch.sh probes the
docker socket and the guest network (container wget to the Mac) every 2 s; hang-run.sh stops at 3 failures in a
row and saves krun-hangdiag.sh output, unix socket queues and a usernet goroutine dump.

## Runs (runs.csv)

| run | libkrun | ssh path | forwarder | result |
| --- | --- | --- | --- | --- |
| r3 | lab | usernet | ssh | stall after ~120 s |
| r4 | lab | usernet | ssh | stall after 80 s |
| r7 | lab | usernet | ssh | stall after 90 s |
| r8 | lab + rx fix | usernet | ssh | ok, 900 s |
| r9 | lab | vsock | ssh | ok, 600 s |
| r10 | lab + rx fix | vsock | ssh | ok, 600 s |
| r11 | lab | vsock | grpc | guest network dead after 365 s, docker socket alive |

r1/r2 ran without `offloading=true` and without load e (r1 ok for 420 s); r5/r6 are void (`docker run` json logs
filled the data disk; fixed with `--log-driver none`). Whether offloading or load e is the necessary trigger was
not isolated; the daily profile has both. The first `ab` run after each VM start fails (forward not yet set up).

## Stuck layer

The stall is in the virtio-net RX path of libkrun; usernet and everything behind it only follow.

- Docker socket, `ssh` without mux and the usernet ssh banner all time out; the ssh mux process is alive. Load ends,
  the VM goes idle, the stall stays (as on the daily profile).
- usernet (gvisor-tap-vsock v0.9.1): 0 % CPU, ~25 fds, normal RSS. Goroutine dump: one goroutine in
  `tap.(*Switch).txBuf` (switch.go:195) has been in IO wait for 14 min writing a frame to the krunkit socket while
  holding the switch mutex; 940-1300 goroutines wait for that mutex (switch.go:186). So every flow through usernet
  stops: ssh forward (docker.sock, published ports), NAT, DNS.
- Host unix socket usernet <-> krunkit: data queued in both directions, nobody reads. krunkit's virtio-net worker
  thread sleeps in kevent (sample).
- The guest is alive: guest agent events over vsock keep coming, ssh over vsock works (r11).

This matches upstream libkrun commit 8e560f62 "virtio/net/worker: re-arm rx notifications while a frame is
deferred" (libkrun/libkrun#1017, merged 2026-12-14, not in a release yet): when the guest RX ring is full the
worker keeps one frame and waits for the next guest notification, which with EVENT_IDX can be lost, so the worker
never reads the socket again. The lab libkrun branches predate it. gvisor-tap-vsock#617 (NETDEV WATCHDOG under
load with krunkit) was also closed by its reporter as a libkrun bug. The vendored gvisor-tap-vsock v0.9.1 is the
latest release.

## Fixes

1. libkrun RX re-arm (root cause): 8e560f62 applied to the pin (bench/hang-vsock/libkrun-net-rx-rearm.patch; only
   conflicts were `pub(crate)` and a let-chain for edition 2021). No stall in 900 s + 600 s.
2. ssh over vsock: guest socket unit `ListenStream=vsock::22`, `Accept=yes`, `sshd -i`
   (bench/hang-vsock/). No override needed: Lima's krunkit driver already defaults `ssh.overVsock` to true for
   Linux guests and only falls back to usernet because systemd 255 has no vsock sshd. Hostagent logs "Detected SSH
   server is listening on the vsock port; changed 127.0.0.1:<port> to proxy for the vsock port". Takes docker.sock
   and published-port forwards off usernet, so the docker CLI survives a usernet stall, but container networking
   still dies (r11).
3. `portForwarder: grpc`: does not prevent the stall and costs ~30 % on short connections (ab).

## Throughput (tput.csv, tput-ab.csv; medians of 3 rounds, unloaded)

| config | exec 2 GiB MB/s | 20 x exec true, ms each | ab -c 50 rps | ab -k rps |
| --- | --- | --- | --- | --- |
| lab, usernet ssh | 131 | 33 | 18702 | 35648 |
| lab + rx fix, usernet ssh | 117 | 35 | 16469 | 33665 |
| lab, vsock ssh | 129 | 34 | 16676 | 38650 |
| lab + rx fix, vsock ssh | 123 | 34 | 15926 | 35974 |
| lab, vsock ssh + grpc | 143 | 35 | 12454 | 32526 |

Interleaved A/B (tput-ab.csv, 2 x 3 rounds each, alternating VM restarts): rx fix 128 MB/s, 18490 rps; lab 130
MB/s, 17920 rps. The differences in the first table are host noise; the fix costs nothing measurable.

## Recommendation

Ship the libkrun RX fix; add ssh over vsock as defence in depth (docker CLI and `colima ssh` stay usable for
diagnosis if the network path ever wedges again). Leave the port forwarder on ssh.
