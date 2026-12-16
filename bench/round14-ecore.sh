#!/usr/bin/env bash
# Usage: round14-ecore.sh krun|vmm  -- the round 9 E-core subset with the running VM processes under darwin background
# (round8-lib.sh pin): lat, read (micro.sh, bench-fs.sh with find_cold) and the write set, 3 runs alone, then one run
# under 6 busy Python loops on the efficiency cores (round 10 load). Each loaded step is capped at 3x its median
# unloaded time or 20 min and then recorded as aborted. Rows label,test,value in ecore.csv, step times in ecore-steps.csv.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
. "$here/app.sh"
. "$here/${R14_LIB:-round14-lib.sh}"
e=$1 ctx=$(ctx_of "$1")
out=$r14/ecore.csv steps=$r14/ecore-steps.csv

lat_step() {
  if [[ $e == krun ]]; then
    kssh sh -c "sudo sh -c 'echo 3 > /proc/sys/vm/drop_caches'; $lab/tools/lat-linux-arm64 $lab/lat 20000"
  else
    edocker "$e" run --rm --privileged -v "$lab/lat:/lat" -v "$lab/tools:/t:ro" alpine:3 sh -c 'echo 3 > /proc/sys/vm/drop_caches; /t/lat-linux-arm64 /lat 20000'
  fi | tee -a "$r14/lat-$1.txt" | awk -v l="$1" '$1 ~ /^(getattr|lookup_missing|open_close)$/ {
      for (f = 2; f <= NF; f++) { if ($f ~ /^p50=/) p50 = (substr($f, 5) != "" ? substr($f, 5) : $(f+1)); if ($f ~ /^p90=/) p90 = (substr($f, 5) != "" ? substr($f, 5) : $(f+1)) }
      print l "," $1 "_p50," p50; print l "," $1 "_p90," p90 }' | tee -a "$out"
}
micro_step() { "$here/micro.sh" "$ctx" "$1" | tee -a "$out"; }
fs_step() { "$here/bench-fs.sh" "$ctx" "$1" | grep -v find_warm_twice | tee -a "$out"; }
write_step() { "$here/round7-write.sh" "$ctx" "$1" bind 2>/dev/null | grep -v host_files | tee -a "$out"; }

trap 'load_off; pin "$e" off' EXIT
power_check "ecore $e start" || exit 4
lando_e "$e" start >>"$r14/lando-start-$e.log" 2>&1; lando_check "lando start ecore $e" # micro.sh runs in the app
pin "$e" on
for i in 1 2 3; do
  power_check "ecore $e alone $i" || exit 4
  w0=$(date +%s)
  for s in lat micro fs write; do
    capped_step "$e" 3600 "${s}_step" "$e-bg-$i"
    echo "$e-bg-$i,$s,$STEP_SECS,$(power_src)" | tee -a "$steps"
  done
  slept_since "$w0" && echo "# sleep during ecore $e alone $i: rerun needed" | tee -a "$r14/power.log"
done

power_check "ecore $e load" || exit 4
w0=$(date +%s)
load_on
for s in lat micro fs write; do
  med=$(grep "^$e-bg-[123],$s," "$steps" | cut -d, -f3 | sort -n | sed -n 2p)
  cap=$(python3 -c "print(min(3 * $med, 1200))")
  if capped_step "$e" "$cap" "${s}_step" "$e-bg-load"; then
    echo "$e-bg-load,$s,$STEP_SECS,$(power_src)" | tee -a "$steps"
  else
    echo "$e-bg-load,$s,aborted after $STEP_SECS s (cap $cap s),$(power_src)" | tee -a "$steps"
    [[ $s == write ]] && rm -rf "$lab/inotify-test/r7w"
  fi
done
load_off
slept_since "$w0" && echo "# sleep during ecore $e load: rerun needed" | tee -a "$r14/power.log"
pin "$e" off
power_check "ecore $e done"
