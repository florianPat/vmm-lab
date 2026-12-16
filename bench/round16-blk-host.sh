#!/usr/bin/env bash
# Usage: round16-blk-host.sh [label] [n]  -- host floor for a guest FLUSH: on a 32 MiB scratch file next to the krun
# data disk image, n (default 5000) rounds of 4 KiB pwrite at a random offset + fsync, fsync with nothing dirty,
# pwrite + F_FULLFSYNC (reference) and pwrite alone. CSV results/round16/blk-host.csv: label,test,p50_us,p99_us,n
set -euo pipefail
lab=$(cd "$(dirname "$0")/.." && pwd)
out=$lab/results/round16
mkdir -p "$out"
dir=$HOME/.colima/_lima/_disks/colima-krun
label=${1:-host} n=${2:-5000}
python3 - "$dir/.round16-fsync-probe" "$label" "$n" <<'EOF' | tee -a "$out/blk-host.csv"
import fcntl, os, random, sys, time
path, label, n = sys.argv[1], sys.argv[2], int(sys.argv[3])
size = 32 << 20
fd = os.open(path, os.O_RDWR | os.O_CREAT | os.O_TRUNC, 0o600)
try:
    os.pwrite(fd, b"\0" * size, 0)
    os.fsync(fd)
    buf = os.urandom(4096)
    off = lambda: random.randrange(size // 4096) * 4096
    def pct(v, p): return sorted(v)[min(len(v) - 1, int(len(v) * p))] / 1000
    def run(name, body):
        v = []
        for _ in range(n):
            t = time.perf_counter_ns(); body(); v.append(time.perf_counter_ns() - t)
        print(f"{label},{name},{pct(v, .5):.1f},{pct(v, .99):.1f},{n}")
    run("pwrite_fsync", lambda: (os.pwrite(fd, buf, off()), os.fsync(fd)))
    run("fsync_clean", lambda: os.fsync(fd))
    run("pwrite_only", lambda: os.pwrite(fd, buf, off()))
    os.fsync(fd)
    run("pwrite_fullfsync", lambda: (os.pwrite(fd, buf, off()), fcntl.fcntl(fd, fcntl.F_FULLFSYNC)))
finally:
    os.close(fd)
    os.unlink(path)
EOF
