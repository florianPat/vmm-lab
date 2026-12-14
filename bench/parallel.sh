#!/usr/bin/env bash
# Usage: parallel.sh <label>  -- parallel virtio-fs load in the krun guest. CSV: label,test,seconds
set -euo pipefail
. "$(dirname "$0")/app.sh"
lab=$(cd "$(dirname "$0")/.." && pwd)
export PATH=$lab/bin:$PATH
label=$1
g() { colima ssh -p krun -- bash -c "$1"; }
t() { local s e; s=$(python3 -c 'import time;print(time.time())'); "$@" >/dev/null; e=$(python3 -c 'import time;print(time.time())'); python3 -c "print('%.2f' % ($e-$s))"; }
# 8 processes, each 20k uncached stats (statx with AT_STATX_FORCE_SYNC) on lat/
echo "$label,lat_getattr_8x20k,$(t g "for i in 1 2 3 4 5 6 7 8; do $lab/tools/lat-linux-arm64 $lab/lat 20000 getattr >/dev/null & done; wait")"
# grep over the corpus with 8 workers, attributes expired (attr 1 s) but pages cached
g "find $lab/corpus/cms -type f > /tmp/files; xargs -a /tmp/files -n 500 cat >/dev/null"
sleep 2
echo "$label,grep_P8_warm,$(t g "xargs -a /tmp/files -P 8 -n 500 grep -l zzqqxx || true")"
sleep 2
echo "$label,grep_P1_warm,$(t g "xargs -a /tmp/files -n 500 grep -l zzqqxx || true")"
# 80 API requests, 8 at a time, through the bench app
req="curl -s -o /dev/null -H 'Host: $APP_HOST' -H 'X-Forwarded-Proto: https' http://apache$APP_API"
docker --context colima-krun exec "$APP-php-1" sh -c "$req" >/dev/null
echo "$label,api_80req_c8,$(t docker --context colima-krun exec "$APP-php-1" sh -c "seq 80 | xargs -P 8 -I{} $req")"
echo "$label,api_80req_c1,$(t docker --context colima-krun exec "$APP-php-1" sh -c "seq 80 | xargs -P 1 -I{} $req")"
