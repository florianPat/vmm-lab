#!/usr/bin/env bash
# Usage: round7-http.sh <docker-context> <label> [extra host base URL, e.g. http://<vm-ip>]
# nginx (static 200-byte file) and php -S (small JSON) on published ports 18080/18081; 1000 sequential requests
# with keep-alive and with Connection: close, and 4000 requests 16 at a time, from the host and from a client
# container on the same docker network. CSV: label,where,test,p50_ms,p90_ms,mean_ms|req_s
set -uo pipefail
. "$(dirname "$0")/app.sh"
here=$(cd "$(dirname "$0")" && pwd)
. "$here/round7-lib.sh"
ctx=$1 label=$2 extra=${3:-}
php=$PHP_IMAGE
d() { docker --context "$ctx" "$@"; }
d rm -f r7nginx r7php >/dev/null 2>&1; d network rm r7net >/dev/null 2>&1
d network create r7net >/dev/null
d run -d --name r7nginx --network r7net -p 18080:80 nginx:1.27-alpine sh -c \
  'head -c 200 /dev/zero | tr "\0" x > /usr/share/nginx/html/s.txt; exec nginx -g "daemon off;"' >/dev/null
d run -d --name r7php --network r7net -p 18081:8000 -e PHP_CLI_SERVER_WORKERS=8 -v "$lab/tools:/t:ro" "$php" \
  php -n -S 0.0.0.0:8000 /t/r7dyn.php >/dev/null
for _ in $(seq 60); do curl -sf -o /dev/null http://127.0.0.1:18080/s.txt && curl -sf -o /dev/null http://127.0.0.1:18081/ && break; sleep 1; done
stats() { python3 -c "
import sys, statistics as st
v = sorted(float(x) * 1000 for x in sys.stdin.read().split())
print('$1,%.3f,%.3f,%.3f' % (v[len(v)//2], v[int(len(v)*.9)], st.mean(v)))"; }
args() { local i; for i in $(seq "$2"); do printf -- '-o /dev/null %s ' "$1"; done; }
run_curl() { # where cmd-prefix
  local where=$1; shift
  local name url
  for name in static dyn; do
    case $where in
      host) url=http://127.0.0.1:1808$([[ $name == static ]] && echo 0/s.txt || echo 1/) ;;
      c2c) url=http://$([[ $name == static ]] && echo r7nginx/s.txt || echo r7php:8000/) ;;
      *) url=$where:$([[ $name == static ]] && echo 18080/s.txt || echo 18081/) ;;
    esac
    "$@" sh -c "curl -s -w '%{time_total}\n' $(args "$url" 1000)" | stats "$label,$where,${name}_keepalive"
    "$@" sh -c "curl -s -H 'Connection: close' -w '%{time_total}\n' $(args "$url" 1000)" | stats "$label,$where,${name}_close"
    # URLs come from a config on stdin (4000 arguments exceed a container's argument limit); busybox date has no %N.
    local clock="python3 -c 'import time; print(time.time())'"
    [[ $where == c2c ]] && clock="cut -d' ' -f1 /proc/uptime"
    "$@" sh -c "s=\$($clock); yes 'url = $url
output = /dev/null' | head -8000 | curl -s --parallel --parallel-max 16 -K -; e=\$($clock); awk -v s=\$s -v e=\$e 'BEGIN{printf \"$label,$where,${name}_parallel16,%d req/s\\n\", 4000 / (e - s)}'"
  done
}
run_curl host env
[[ -n $extra ]] && run_curl "$extra" env
run_curl c2c d run --rm --network r7net "$php"
d rm -f r7nginx r7php >/dev/null; d network rm r7net >/dev/null
