#!/usr/bin/env bash
# Usage: round17-host.sh [reps]  -- host micro benchmark (bench/round17-pwbench.c) on scratch files next to the krun
# data disk image: what makes a 4 KiB pwritev slow. Cases: sparse file (holes), F_PREALLOCATE'd, written + cached,
# written + evicted from the page cache, APFS clone, fsync or not, iovec count, F_NOCACHE fd, whole 16 KiB pages,
# a journal-like sequential stream of 12 KiB writes cold / with F_RDADVISE ahead / warm.
# CSV results/round17/host.csv: label,blocks,order,fsync,iovcnt,pw_p50_us,pw_p90_us,pw_p99_us,pw_mean_us,fs_p50_us,fs_p99_us
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
out=$here/../results/round17
mkdir -p "$out/raw"
pw=$out/raw/pwbench
cc -O2 -o "$pw" "$here/round17-pwbench.c"
dir=~/.colima/_lima/_disks/colima-krun
f=$dir/.r17-probe g=$dir/.r17-clone
trap 'rm -f "$f" "$g"' EXIT
csv=$out/host.csv
[[ -s $csv ]] || echo label,blocks,order,fsync,iovcnt,pw_p50_us,pw_p90_us,pw_p99_us,pw_mean_us,fs_p50_us,fs_p99_us >"$csv"
run() { "$pw" "$@" | tee -a "$csv"; }
cold() { rm -f "$f"; "$pw" "$f" fill $((256 << 20)); "$pw" "$f" evict; }

for _ in $(seq "${1:-2}"); do
  rm -f "$f"; truncate -s 1g "$f"
  run "$f" run sparse-4k-rand-first 4096 rand 1 1
  run "$f" run sparse-4k-rand-again 4096 rand 1 1
  rm -f "$f"; truncate -s 1g "$f"
  run "$f" run sparse-4k-seq-first 4096 seq 1 1
  rm -f "$f"; "$pw" "$f" prealloc $((16 << 20)) >/dev/null; truncate -s 1g "$f"
  run "$f" run prealloc-4k-rand-first 4096 rand 1 1
  cold; dd if=/dev/zero of="$f" bs=1m count=16 conv=notrunc 2>/dev/null
  run "$f" run cached-4k-rand 4096 rand 1 1
  cold
  PW_STRIDE=16384 run "$f" run uncached-4k-rand 2048 rand 1 1
  PW_STRIDE=16384 run "$f" run uncached-4k-rand-nofsync 2048 rand 0 1 8192
  PW_STRIDE=16384 PW_NOCACHE=1 run "$f" run uncached-4k-rand-F_NOCACHE 2048 rand 1 1 16384
  PW_SIZE=12288 PW_STRIDE=16384 run "$f" run uncached-12k-3iov-rand 2048 rand 1 3 24576
  PW_SIZE=16384 run "$f" run uncached-16k-wholepage-rand 2048 rand 1 1 32768
  rm -f "$g"; cp -c "$f" "$g"
  PW_STRIDE=16384 run "$g" run clone-of-cached-4k-rand 2048 rand 1 1
  cold
  PW_SIZE=12288 PW_STRIDE=16384 run "$f" run journal-12k-seq-cold 2000 seq 1 3 4
  PW_SIZE=12288 PW_STRIDE=16384 PW_ADVISE=65536 run "$f" run journal-12k-seq-cold-rdadvise64k 2000 seq 1 3 8004
  PW_SIZE=12288 PW_STRIDE=16384 PW_ADVISE=262144 run "$f" run journal-12k-seq-cold-rdadvise256k 2000 seq 1 3 16004
  PW_SIZE=12288 PW_STRIDE=16384 run "$f" run journal-12k-seq-warm 2000 seq 1 3 4
done
