#!/usr/bin/env bash
# Usage: pause-bench.sh <docker-context> <label>
# Warm requests after a 3 s pause, so attribute caches have expired as in a save-and-reload loop.
# CSV: label,test,seconds (median of 6)
set -euo pipefail
. "$(dirname "$0")/app.sh"
ctx=$1 label=$2
req() { docker --context "$ctx" exec "$APP-php-1" curl -s -o /dev/null -w '%{time_total}\n' -H "Host: $APP_HOST" -H 'X-Forwarded-Proto: https' "http://apache$1"; }
median() { sort -n | awk '{a[NR]=$1} END{print a[int((NR+1)/2)]}'; }
paused() { local u=$1; req "$u" >/dev/null; for _ in 1 2 3 4 5 6; do sleep 3; req "$u"; done | median; }
echo "$label,fe_after_3s_pause_median6,$(paused "$APP_FE")"
echo "$label,api_after_3s_pause_median6,$(paused "$APP_API")"
