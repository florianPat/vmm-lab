#!/usr/bin/env bash
# Usage: round28-lando.sh <order, e.g. "A B B A A B">
# api_warm and http_static_x50 of the full Lando app (lando-setup.sh ran on colima-ktest before) with libA/libB, fresh
# boot each, and on Docker VMM (desktop-linux, app containers already there) after every step.
# CSV: engine,run,test,seconds
set -uo pipefail
lab=$(cd "$(dirname "$0")/.." && pwd); . "$lab/bench/app.sh"
out=$lab/results/round28/lando.csv
[[ -s $out ]] || echo "engine,run,test,seconds" >"$out"
up() {
  docker --context "$1" start "$APP"-{database,redis,php,apache}-1 >/dev/null || return 1
  for _ in $(seq 60); do [[ $(code "$1") == 200 ]] && return 0; sleep 1; done
  echo "app on $1 does not answer with 200" >&2; return 1
}
code() { docker --context "$1" exec "$APP-php-1" curl -s -o /dev/null -w '%{http_code}' -H "Host: $APP_HOST" -H 'X-Forwarded-Proto: https' "http://apache$APP_API"; }
measure() { # <context> <engine,run>
  docker --context "$1" exec -w /var/www/html/api "$APP-php-1" bin/console cache:clear -q || return 1
  docker --context "$1" exec "$APP-php-1" sh -c "for i in \$(seq 70); do curl -s -o /dev/null -w '%{http_code} %{time_total}\n' -H 'Host: $APP_HOST' -H 'X-Forwarded-Proto: https' http://apache$APP_API; done" |
    awk -v l="$2" 'NR > 10 { if ($1 != 200) bad++; print $2 | "sort -n >/tmp/r28-t" } END { close("sort -n >/tmp/r28-t"); if (bad) print l ",api_warm_bad," bad }'
  awk -v l="$2" '{ a[NR] = $1 } END { printf "%s,api_warm_median60,%.4f\n", l, a[int((NR + 1) / 2)] }' /tmp/r28-t
  for _ in 1 2 3; do
    s=$(docker --context "$1" exec "$APP-php-1" php -n -r '$s = microtime(true); exec($argv[1]); printf("%.3f", microtime(true) - $s);' \
      "for i in \$(seq 50); do curl -s -o /dev/null -H 'Host: $APP_HOST' http://apache$APP_STATIC; done")
    echo "$2,http_static_x50,$s"
  done
}
n=0
for l in $1; do
  n=$((n + 1))
  bash "$lab/bench/round28-boot.sh" "$l" >/dev/null 2>&1; up colima-ktest || exit 1; sleep 5
  measure colima-ktest "krun-$l,$n"
  up desktop-linux || exit 1; measure desktop-linux "docker-vmm,$n"
done | tee -a "$out"
echo LANDODONE
