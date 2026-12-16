#!/usr/bin/env bash
# Usage: round19-host.sh [runs]  -- host micro benchmark (bench/round19-syncbench.c) next to the krun data disk image:
# 4 KiB pwrite + fsync vs + fdatasync (vs no sync) on a preallocated, cached file and on a sparse file (writes fill
# holes, so every sync also commits new extents), 5000 rounds each, modes interleaved per run.
# CSV results/round19/host.csv: label,mode,rounds,total_p50_us,total_p99_us,sync_p50_us,sync_p99_us,sync_mean_us
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
out=$here/../results/round19
mkdir -p "$out/raw"
sb=$out/raw/syncbench
cc -O2 -o "$sb" "$here/round19-syncbench.c"
dir=~/.colima/_lima/_disks/colima-krun
f=$dir/.r19-probe
trap 'rm -f "$f"' EXIT
csv=$out/host.csv
[[ -s $csv ]] || echo label,mode,rounds,total_p50_us,total_p99_us,sync_p50_us,sync_p99_us,sync_mean_us >"$csv"
for i in $(seq "${1:-5}"); do
  rm -f "$f"; dd if=/dev/urandom of="$f" bs=1m count=64 2>/dev/null; cat "$f" >/dev/null; sync
  for m in fsync fdatasync none; do "$sb" "$f" "$m" 5000 64 "cached-$i" | tee -a "$csv"; done
  for m in fsync fdatasync; do rm -f "$f"; truncate -s 1g "$f"; "$sb" "$f" "$m" 5000 1024 "sparse-$i" | tee -a "$csv"; done
done
