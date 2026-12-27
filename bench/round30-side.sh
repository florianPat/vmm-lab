#!/usr/bin/env bash
# Usage: round30-side.sh vite|typo3 <label>   runs in the project directory, on the Mac or in a container. CSV: label,test,seconds
set -uo pipefail
l=$2; here=$(cd "$(dirname "$0")" && pwd)
now() { [[ $l == native* ]] && perl -MTime::HiRes=time -e 'printf "%.3f", time' || date +%s.%N; }
t() { local n=$1 s e; shift; s=$(now); "$@" >/tmp/r30.log 2>&1 || { echo "$l,$n,FAILED"; tail -5 /tmp/r30.log >&2; return; }; e=$(now); awk "BEGIN { printf \"$l,$n,%.3f\\n\", $e - $s }"; }
case $1 in
  vite)
    clean() { find node_modules -mindepth 1 -maxdepth 1 -exec rm -rf {} +; } # node_modules may be a mount point
    mkdir -p node_modules
    t rm_node_modules clean
    t npm_install npm install --prefer-offline --no-audit --no-fund
    echo "$l,dev_cold,$(node "$here/round30-dev.mjs" --force)"
    for _ in 1 2 3; do echo "$l,dev_warm,$(node "$here/round30-dev.mjs")"; done
    for _ in 1 2; do t build node node_modules/vite/bin/vite.js build; done ;;
  typo3)
    P="php -d memory_limit=512M -d opcache.enable=1 -d opcache.jit=disable -d opcache.memory_consumption=256 -d opcache.max_accelerated_files=30000 -d opcache.revalidate_freq=0 -d realpath_cache_size=4096K -d display_errors=0"
    $P -S 127.0.0.1:8199 -t public >/tmp/r30srv.log 2>&1 & srv=$!; trap 'kill $srv' EXIT; sleep 1
    req() { curl -s -o /tmp/r30.body -w '%{http_code} %{time_total}\n' "http://127.0.0.1:8199$1"; }
    many() { # <test> <url>: median of 30 after 5
      for _ in 1 2 3 4 5; do req "$2" >/dev/null; done
      for _ in $(seq 30); do req "$2"; done | sort -k2 -n | awk -v l="$l,$1" '$1 != 200 { bad = $1 } { a[NR] = $2 } END { print l "," (bad ? "FAILED " bad : a[15]) }'
    }
    t cache_flush $P vendor/bin/typo3 cache:flush
    echo "$l,fe_first_after_flush,$(req / | cut -d' ' -f2)"
    many fe_warm /; many be_login_warm /typo3/login
    t cache_warmup $P vendor/bin/typo3 cache:warmup
    for _ in 1 2 3; do t cli_list $P vendor/bin/typo3 list; done ;;
esac
