#!/usr/bin/env bash
# Usage: lando-bench.sh <docker-context> <label>
# Real-world Lando workload on the benchmark app. CSV: label,test,seconds
set -euo pipefail
. "$(dirname "$0")/app.sh"
ctx=$1 label=$2
here=$(cd "$(dirname "$0")" && pwd)
L() { "$here/lando-on.sh" "$ctx" "$@" >/dev/null 2>&1; }
now() { python3 -c 'import time; print(time.monotonic())'; }
t() {
  local name=$1; shift
  local s; s=$(now)
  "$@"
  python3 -c "print('$label,$name,%.2f' % ($(now) - $s))"
}
req() { docker --context "$ctx" exec "$APP-php-1" curl -s -o /dev/null -w '%{time_total}\n' -H "Host: $APP_HOST" -H 'X-Forwarded-Proto: https' "http://apache$1"; }
median() { sort -n | awk '{a[NR]=$1} END{print a[int((NR+1)/2)]}'; }
reqs() { local n=$1 u=$2; for _ in $(seq "$n"); do req "$u"; done | median; }

FE=$APP_FE
BE=$APP_BE
API=$APP_API

L stop
t lando_start L start
docker --context "$ctx" restart "$APP-apache-1" >/dev/null
t typo3_cache_flush L typo3 cache:flush
echo "$label,fe_first_after_flush,$(req $FE)"
echo "$label,fe_warm_median10,$(reqs 10 $FE)"
echo "$label,be_median10,$(reqs 10 $BE)"
t symfony_cache_clear L console cache:clear
echo "$label,api_first_after_clear,$(req $API)"
echo "$label,api_warm_median20,$(reqs 20 $API)"
t composer_dump_autoload_cms L composer-cms dump-autoload -o
t typo3_list L typo3 list
