#!/usr/bin/env bash
# Usage: round10-ecore-load.sh [label]
# krun relaunched on the efficiency cores (KRUN_LAB_ECORE=1), then the read set once without and once with a host load
# on the same cores (6 busy Python loops under taskpolicy -c background, as weakmac-contention.sh), then the round 8
# write set once under that load. Rows label,test,value in results/round10/ecore-load.csv. krun is left running in
# the normal (unpinned) configuration.
set -uo pipefail
. "$(dirname "$0")/app.sh"
. "$(dirname "$0")/round10-lib.sh"
label=${1:-r10-ecore}
out=$r10/ecore-load.csv
d() { docker --context colima-krun "$@"; }
mono() { python3 -c 'import time; print(time.monotonic())'; }
corpus=$lab/corpus/cms
loadpids=()
load_on() {
  local i
  # Separate processes instead of weakmac-hostload.py: multiprocessing workers outlive a killed parent.
  for i in 1 2 3 4 5 6; do
    taskpolicy -c background python3 -c 'x = i = 0
while True:
    x += i; i += 1' &
    loadpids+=($!)
  done
  echo "# $(date '+%T') host load on: ${loadpids[*]}" >&2
}
load_off() {
  [[ ${#loadpids[@]} -gt 0 ]] && kill "${loadpids[@]}" 2>/dev/null
  wait "${loadpids[@]}" 2>/dev/null
  echo "# $(date '+%T') host load off" >&2
  loadpids=()
}
trap load_off EXIT
capped() { timeout 1200 "$@" || echo "$label,timeout_or_error,${1##*/}" | tee -a "$out"; }
read_set() { # <label>
  local l=$1 s
  power_gate "read $l"
  colima ssh -p krun -- sh -c "sudo sh -c 'echo 3 > /proc/sys/vm/drop_caches'; $lab/tools/lat-linux-arm64 $lab/lat 20000" |
    tee "$r10/lat-$l.txt" | awk -v l="$l" '$1 ~ /^(getattr|lookup_missing|open_close)$/ {
      for (f = 2; f <= NF; f++) { if ($f ~ /^p50=/) p50 = (substr($f, 5) != "" ? substr($f, 5) : $(f+1)); if ($f ~ /^p90=/) p90 = (substr($f, 5) != "" ? substr($f, 5) : $(f+1)) }
      print l "," $1 "_p50," p50; print l "," $1 "_p90," p90 }' | tee -a "$out"
  echo "$l,open_read_bind_20k,$(d exec "$APP-php-1" php -n -r '$s=microtime(true); for($i=0;$i<20000;$i++){file_get_contents("/var/www/html/api/composer.json");} printf("%.3f", microtime(true)-$s);')" | tee -a "$out"
  d run --rm -v "$corpus:/src:ro" vmm-bench find /src -type f >/dev/null # warm the caches
  s=$(mono)
  d run --rm -v "$corpus:/src:ro" vmm-bench sh -c 'find /src -type f -printf "%s\n" | wc -l' >/dev/null
  echo "$l,find_warm,$(python3 -c "print('%.2f' % ($(mono) - $s))")" | tee -a "$out"
}

KRUN_LAB_ECORE=1 krun_rec
echo "# krunkit: $(ps -o args= -p "$(pgrep -f 'bin/krunkit .*colima-krun' | head -1)" | cut -c1-40)" >&2
d start "$APP-php-1" >/dev/null
sleep 20
read_set "$label-alone"
load_on
sleep 5
read_set "$label-load"
power_gate "write $label-load"
capped "$lab/bench/round7-write.sh" colima-krun "$label-load" bind 2>/dev/null | grep -v host_files | tee -a "$out"
load_off
d stop "$APP-php-1" >/dev/null
krun_rec
