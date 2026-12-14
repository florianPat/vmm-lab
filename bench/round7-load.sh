#!/usr/bin/env bash
# Usage: round7-load.sh krun|vmm <label> [host load processes, default 11]
# Request latency without and with a CPU-bound host load on all cores (busy Python loops at default QoS, no
# taskpolicy; not weakmac-hostload.py, whose forkserver children outlive a kill of the parent), plus per-thread core type, clock and priority of the VM process (tools/threadperf.py) during the
# measurement. CSV: label,test,value; threadperf rows to results/round7/threads.csv.
set -uo pipefail
. "$(dirname "$0")/app.sh"
here=$(cd "$(dirname "$0")" && pwd)
. "$here/round7-lib.sh"
eng=$1 label=$2 procs=${3:-11}
power_gate "load $label"
if [[ $eng == krun ]]; then
  ctx=colima-krun; pid=$(pgrep -f 'bin/krunkit .*colima-krun' | head -1)
else
  ctx=desktop-linux; pid=$(ps -axo pid=,rss=,comm= | awk '/com.docker.sailor/{print $2, $1}' | sort -rn | head -1 | cut -d' ' -f2)
fi
d() { docker --context "$ctx" "$@"; }
d start $(d ps -aq --filter name="$APP") >/dev/null
sleep 3
lat() {
  if [[ $eng == krun ]]; then
    colima ssh -p krun -- sh -c "sudo sh -c 'echo 3 > /proc/sys/vm/drop_caches'; $lab/tools/lat-linux-arm64 $lab/lat 5000"
  else
    d run --rm --privileged -v "$lab/lat:/lat" -v "$lab/tools:/t:ro" alpine sh -c 'echo 3 > /proc/sys/vm/drop_caches; /t/lat-linux-arm64 /lat 5000'
  fi
}
measure() { # tag
  python3 "$lab/tools/threadperf.py" "$pid" 12 "$label-$1" | tail -n +2 >>"$r7/threads.csv" &
  local tp=$!
  for i in 1 2 3; do
    echo "$label-$1,open_read_bind_20k,$(d exec "$APP-php-1" php -n -r '$s=microtime(true); for($i=0;$i<20000;$i++){file_get_contents("/var/www/html/api/composer.json");} printf("%.3f", microtime(true)-$s);')"
  done
  lat | sed -nE "s/^(getattr|open_close|lookup_missing) .*p50= *([0-9.]+) p90= *([0-9.]+).*/$label-$1,\1_p50_p90_us,\2\/\3/p"
  wait $tp
}
measure idle
loadpids=()
for _ in $(seq "$procs"); do python3 -c 'while True: pass' & loadpids+=($!); done
sleep 3
python3 "$here/weakmac-cores.py" 3 | sed "s/^/# $label cores under load: /" >&2
measure load
kill "${loadpids[@]}"; wait "${loadpids[@]}" 2>/dev/null
echo "# $label done: $(power_state)" >&2
