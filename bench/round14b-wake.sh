#!/usr/bin/env bash
# Usage: round14b-wake.sh krun|vmm <label>  -- cross-vCPU wakeup cost in a container, 3 runs each:
# pipe_any (perf bench sched pipe, scheduler places the two tasks), pipe_same (both pinned to CPU 0),
# pipe_cross (python pipe ping-pong, one side pinned to CPU 0, the other to CPU 1), futex_wake (perf bench futex wake,
# 1 waker, nproc waiters). Results: results/round14b/wake.csv (usecs per round trip / ms).
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
. "$here/round14b-lib.sh"
e=$1 l=$2
CSV=wake.csv
# shellcheck disable=SC2016
edocker "$e" run --rm --name r14bwake python:3-alpine sh -c '
apk add -q perf util-linux >/dev/null 2>&1
cross() { python3 - "$1" "$2" <<EOF
import os, sys, time
a, b = int(sys.argv[1]), int(sys.argv[2])
r1, w1 = os.pipe(); r2, w2 = os.pipe(); n = 100000
if os.fork() == 0:
    os.sched_setaffinity(0, {b})
    for _ in range(n): os.read(r1, 1); os.write(w2, b"x")
    os._exit(0)
os.sched_setaffinity(0, {a})
t = time.perf_counter()
for _ in range(n): os.write(w1, b"x"); os.read(r2, 1)
print("%.3f" % ((time.perf_counter() - t) / n * 1e6))
EOF
}
for i in 1 2 3; do echo "pipe_any $i $(perf bench sched pipe -l 200000 2>&1 | awk "/usecs\/op/ {print \$1}")"; done
for i in 1 2 3; do echo "pipe_same $i $(taskset -c 0 perf bench sched pipe -l 200000 2>&1 | awk "/usecs\/op/ {print \$1}")"; done
for i in 1 2 3; do echo "py_pipe_same $i $(cross 0 0)"; done
for i in 1 2 3; do echo "py_pipe_cross $i $(cross 0 1)"; done
for i in 1 2 3; do echo "futex_wake_ms $i $(perf bench futex wake 2>&1 | grep -v "^\[Run" | sed -n "s/.*threads in \([0-9.]*\) ms.*/\1/p" | tail -1)"; done
' | while read -r t i v; do row "$e $l $t $i $v"; done
