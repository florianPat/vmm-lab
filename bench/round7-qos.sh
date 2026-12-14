#!/usr/bin/env bash
# Usage: round7-qos.sh <label> [vcpu qos] [fs qos]   (ui|in|def|ut, empty = not set)
# Unloaded check of the lab/round7-qos libkrun: restart krun (recommended config) with KRUN_LAB_QOS_VCPU/_FS,
# then open_read_bind_20k three times and lat.sh while tools/threadperf.py samples krunkit's threads.
set -uo pipefail
. "$(dirname "$0")/app.sh"
here=$(cd "$(dirname "$0")" && pwd)
. "$here/round7-lib.sh"
label=$1
power_gate "qos $label"
export KRUN_LAB_QOS_VCPU=${2:-} KRUN_LAB_QOS_FS=${3:-}
krun_rec
grep -h 'lab qos' ~/.colima/_lima/colima-krun/krunkit.log | sort | uniq -c | sed "s/^/# $label /" >&2
pid=$(pgrep -f 'bin/krunkit .*colima-krun' | head -1)
d() { docker --context colima-krun "$@"; }
d start "$APP-php-1" >/dev/null
sleep 3
python3 "$lab/tools/threadperf.py" "$pid" 8 "$label" | tail -n +2 >>"$r7/threads-qos.csv" &
tp=$!
for i in 1 2 3; do
  echo "$label,open_read_bind_20k,$(d exec "$APP-php-1" php -n -r '$s=microtime(true); for($i=0;$i<20000;$i++){file_get_contents("/var/www/html/api/composer.json");} printf("%.3f", microtime(true)-$s);')"
done
"$here/lat.sh" "r7-qos-$label" | sed -nE "s/^(getattr|open_close|lookup_missing|open_read_close) .*p50= *([0-9.]+) p90= *([0-9.]+).*/$label,\1_p50_p90_us,\2\/\3/p"
mv "$lab/results/lat-r7-qos-$label.txt" "$r7/"
wait $tp
