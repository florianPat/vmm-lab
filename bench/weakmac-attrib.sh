#!/usr/bin/env bash
# Usage: weakmac-attrib.sh  -- which polling causes the collapse under host load: krun at 4 vCPU / 4 GiB, pinned,
# Docker Desktop stopped; per halt/guest poll combination open_read_bind_20k and lat.sh (5000) without and with
# the 6-process host load, each capped at 300 s. CSV results/weakmac/attrib.csv: label,test,seconds|p50/p90 us
set -uo pipefail
. "$(dirname "$0")/app.sh"
here=$(cd "$(dirname "$0")" && pwd)
. "$here/weakmac-lib.sh"
out=$wres/attrib.csv
trap '"$here/weakmac-restore.sh" >"$wres/restore2.log" 2>&1' EXIT
docker desktop stop >/dev/null 2>&1
for _ in $(seq 60); do pgrep -f 'Docker Sailor.app' >/dev/null || break; sleep 1; done
sed -i '' -e 's/^cpu: 11$/cpu: 4/' -e 's/^memory: 8$/memory: 4/' ~/.colima/krun/colima.yaml
d() { docker --context colima-krun "$@"; }
openread() { timeout 300 docker --context colima-krun exec "$APP-php-1" php -n -r '$s=microtime(true); for($i=0;$i<20000;$i++){file_get_contents("/var/www/html/api/composer.json");} printf("%.3f\n", microtime(true)-$s);' || { echo timeout_300; d restart "$APP-php-1" >/dev/null; }; }
latp() { timeout 300 colima ssh -p krun -- sh -c "sudo sh -c 'echo 3 > /proc/sys/vm/drop_caches'; $lab/tools/lat-linux-arm64 $lab/lat 5000" | sed -nE 's/^(getattr|open_close) .*p50= *([0-9.]+) p90= *([0-9.]+).*/\1 \2\/\3/p' | tr '\n' ' ' || echo timeout_300; }
for cfg in 50:50 0:50 50:0 0:0; do
  halt=${cfg%:*} poll=${cfg#*:} l=wm-attr-halt$halt-poll$poll
  power_gate "$l"
  KRUN_HALT_POLL_US=$halt KRUN_FS_NOTIFY=1 KRUN_FS_ATTR_TIMEOUT_MS=60000 KRUN_FS_ENTRY_TIMEOUT_MS=60000 \
    KRUN_FS_CACHE=always KRUN_FS_QUEUES=4 "$here/restart-krun.sh" lab >/dev/null 2>&1 || exit 1
  colima ssh -p krun -- sudo sh -c "echo $poll > /sys/module/virtiofs/parameters/poll_us"
  pin krun
  d start $(d ps -aq --filter name="$APP") >/dev/null
  sleep 20
  echo "$l,open_read_bind_20k,$(openread)" | tee -a "$out"
  echo "$l,lat_p50/p90,$(latp)" | tee -a "$out"
  taskpolicy -c background python3 "$here/weakmac-hostload.py" 6 0 >/dev/null & lp=$!
  sleep 3
  echo "$l,load_open_read_bind_20k,$(openread)" | tee -a "$out"
  echo "$l,load_lat_p50/p90,$(latp)" | tee -a "$out"
  pkill -P $lp; kill $lp 2>/dev/null; wait $lp 2>/dev/null
done
