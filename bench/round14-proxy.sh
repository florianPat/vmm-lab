#!/usr/bin/env bash
# Usage: round14-proxy.sh [engine]  -- with Docker Desktop quit: the bench app on krun (or engine) with Lando's normal proxy ports, then
# HTTP on 80 and HTTPS on 443 from the Mac (curl --resolve to 127.0.0.1), who listens there, and the proxy's ports in
# the krun engine. Output in proxy.txt (local log; names of the app stay out of tracked files).
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
. "$here/app.sh"
. "$here/${R14_LIB:-round14-lib.sh}"
e=${1:-krun} o=$r14/proxy.txt; [[ $e == krun ]] || o=$r14/proxy-$e.txt
power_check "proxy" || exit 4
pgrep -f '/Applications/Docker.app/Contents/' >/dev/null && { echo "Docker Desktop is running" >&2; exit 1; }
[[ -n $(eng_pid "$e") ]] || eng_up "$e" proxy
{
  echo "# $(date '+%F %T') lando start on $e, Lando proxy cache: $(cat ~/.lando/cache/proxyCache)"
  lando_e "$e" start 2>&1 | tail -25
  echo "# listeners on 80/443:"; lsof -nP -iTCP:80 -iTCP:443 -sTCP:LISTEN
  echo "# proxy container in $e:"; edocker "$e" ps --filter name=landoproxy --format '{{.Names}} {{.Ports}}'
  for u in "http://$APP_HOST$APP_FE" "https://$APP_HOST$APP_FE" "http://$APP_HOST/" "https://$APP_HOST/"; do
    p=80; [[ $u == https* ]] && p=443
    echo "# $u -> $(curl -sk -o /dev/null --max-time 20 --resolve "$APP_HOST:$p:127.0.0.1" -w '%{http_code} %{time_total}s server=%header{server}' "$u")"
  done
  echo "# normal name resolution: $APP_HOST -> $(dscacheutil -q host -a name "$APP_HOST" | awk '/ip_address/ {print $2}' | head -1)"
  echo "# https://$APP_HOST$APP_FE without --resolve -> $(curl -sk -o /dev/null --max-time 20 -w '%{http_code} %{remote_ip}:%{remote_port}' "https://$APP_HOST$APP_FE")"
  lando_e "$e" stop 2>&1 | tail -3
} 2>&1 | tee "$o"
lando_check proxy
