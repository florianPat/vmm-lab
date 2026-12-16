#!/usr/bin/env bash
# Usage: [MODES="normal bg"] round9-read.sh krun|vmm <label> [runs]  -- read-path benchmarks, [runs] times (default 3)
# per mode: per-op latency (tools/lat.c; getattr, lookup_missing, open_close p50/p90), open_read_bind_20k, and
# bench-fs.sh (find_cold/warm, grep_warm, php_like_stat_10k). bg: taskpolicy -b on the running VM processes, as
# for the round 8 E-core rows. Rows label[-bg],test,value go to results/round9/read.csv.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
. "$here/round9-lib.sh"
vm=$1 label=$2 runs=${3:-3}
ctx=colima-krun; [[ $vm == vmm ]] && ctx=desktop-linux; [[ $vm == vz ]] && ctx=colima-vz
d() { docker --context "$ctx" "$@"; }
lat() {
  if [[ $vm == krun ]]; then
    colima ssh -p krun -- sh -c "sudo sh -c 'echo 3 > /proc/sys/vm/drop_caches'; $lab/tools/lat-linux-arm64 $lab/lat 20000"
  else
    d run --rm --privileged -v "$lab/lat:/lat" -v "$lab/tools:/t:ro" alpine:3 sh -c 'echo 3 > /proc/sys/vm/drop_caches; /t/lat-linux-arm64 /lat 20000'
  fi
}
for mode in ${MODES:-normal bg}; do
  l=$label; [[ $mode == bg ]] && { l=$label-bg; pin "$vm" on; }
  for i in $(seq "$runs"); do
    power_gate "read $l $i"
    lat | tee -a "$r9/lat-$l.txt" | awk -v l="$l" '$1 ~ /^(getattr|lookup_missing|open_close)$/ {
      for (f = 2; f <= NF; f++) { if ($f ~ /^p50=/) p50 = (substr($f, 5) != "" ? substr($f, 5) : $(f+1)); if ($f ~ /^p90=/) p90 = (substr($f, 5) != "" ? substr($f, 5) : $(f+1)) }
      print l "," $1 "_p50," p50; print l "," $1 "_p90," p90 }' | tee -a "$r9/read.csv"
    "$here/micro.sh" "$ctx" "$l" | grep open_read_bind_20k | tee -a "$r9/read.csv"
    "$here/bench-fs.sh" "$ctx" "$l" | grep -v find_warm_twice | tee -a "$r9/read.csv"
  done
  [[ $mode == bg ]] && pin "$vm" off
done
