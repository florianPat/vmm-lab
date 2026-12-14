#!/usr/bin/env bash
# Usage: weakmac-contention.sh none|vmm|krun-full|krun-nopoll <label>
# Host CPU load on the efficiency cores against the pinned VM. CSV (results/weakmac/contention.csv):
#   label,host_job_vm_idle|host_job_vm_busy|host_job_no_vm,seconds   (6 procs x 60M, median of 3)
#   label,guest_loops_per_min_alone|_with_host_load,n                (open_read_20k loop in the php container)
# and one micro/bench-fs/pause/lat pass under continuous host load (label <label>-load in the usual CSVs).
# The VM must already run the right config (weakmac-bench.sh leaves it so).
set -uo pipefail
. "$(dirname "$0")/app.sh"
here=$(cd "$(dirname "$0")" && pwd)
. "$here/weakmac-lib.sh"
mode=$1 label=$2 res=$lab/results out=$wres/contention.csv
job() { taskpolicy -c background python3 "$here/weakmac-hostload.py" 6 60000000; }
median3() { local a b c; a=$(job); b=$(job); c=$(job); printf '%s\n' "$a" "$b" "$c" | sort -n | sed -n 2p; }
power_gate "$label"
if [[ $mode == none ]]; then echo "$label,host_job_no_vm,$(median3)" | tee -a "$out"; exit; fi
if [[ $mode == vmm ]]; then ctx=desktop-linux eng=vmm; else ctx=colima-krun eng=krun; fi
d() { docker --context "$ctx" "$@"; }
pin "$eng"
d start $(d ps -aq --filter name="$APP") >/dev/null
sleep 60
echo "$label,host_job_vm_idle,$(median3)" | tee -a "$out"
g_start() {
  d exec "$APP-php-1" sh -c 'rm -f /tmp/stopG; : >/tmp/gcount'
  d exec -d "$APP-php-1" sh -c 'while [ ! -f /tmp/stopG ]; do php -n -r "for(\$i=0;\$i<20000;\$i++){file_get_contents(\"/var/www/html/api/composer.json\");}"; echo >>/tmp/gcount; done'
}
g_stop() { d exec "$APP-php-1" sh -c 'touch /tmp/stopG; sleep 3; wc -l </tmp/gcount'; }
g_start; sleep 60; n=$(g_stop)
echo "$label,guest_loops_per_min_alone,$n" | tee -a "$out"
g_start; t=$(median3); n=$(g_stop)
echo "$label,host_job_vm_busy,$t" | tee -a "$out"
echo "$label,guest_loops_while_busy_job_total,$n" | tee -a "$out"
taskpolicy -c background python3 "$here/weakmac-hostload.py" 6 0 >/dev/null & lp=$!
sleep 3
g_start; sleep 60; n=$(g_stop)
echo "$label,guest_loops_per_min_with_host_load,$n" | tee -a "$out"
# krun full under load took ~3 h on battery; each script gets 20 min, leftovers die with the container restart
capped() { timeout 1200 "$@" || { echo "$label,timeout_1200s,${1##*/}" | tee -a "$out"; d restart "$APP-php-1" "$APP-apache-1" >/dev/null; }; }
capped "$here/micro.sh" "$ctx" "$label-load" | tee -a "$res/micro.csv"
capped "$here/bench-fs.sh" "$ctx" "$label-load" | tee -a "$res/knobs.csv"
capped "$here/pause-bench.sh" "$ctx" "$label-load" | tee -a "$res/pause.csv"
if [[ $eng == krun ]]; then
  capped "$here/lat.sh" "$label-load" >/dev/null
else
  d run --rm --privileged -v "$lab/lat:/lat" -v "$lab/tools:/t:ro" alpine sh -c \
    'echo 3 > /proc/sys/vm/drop_caches; /t/lat-linux-arm64 /lat 20000' >"$res/lat-$label-load.txt"
fi
pkill -P $lp; kill $lp 2>/dev/null; wait $lp 2>/dev/null
echo "$label,power_end,$(power_state)" >>"$out"
