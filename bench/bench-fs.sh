#!/usr/bin/env bash
# Usage: bench-fs.sh <docker-context> <label>
# Quick metadata/read test on the bind-mounted corpus, CSV: label,test,seconds
set -euo pipefail
ctx=$1 label=$2
corpus=$(cd "$(dirname "$0")/.." && pwd)/corpus/cms
d() { docker --context "$ctx" "$@"; }
t() {
  local name=$1; shift
  local s e
  s=$(python3 -c 'import time; print(time.monotonic())')
  d run --rm -v "$corpus:/src:ro" vmm-bench sh -c "$*" >/dev/null
  e=$(python3 -c 'import time; print(time.monotonic())')
  python3 -c "print('$label,$name,%.2f' % ($e - $s))"
}
d run --rm --privileged --pid=host vmm-bench sh -c 'sync; echo 3 > /proc/sys/vm/drop_caches'
t find_cold 'find /src -type f -printf "%s\n" | wc -l'
t find_warm 'find /src -type f -printf "%s\n" | wc -l'
t find_warm_twice_in_one 'find /src -type f -printf "%s\n" >/dev/null; find /src -type f -printf "%s\n" | wc -l'
t grep_warm 'rg -c --no-ignore -t php namespace /src | wc -l'
t php_like_stat_10k 'find /src/vendor -name "*.php" | head -10000 > /tmp/l; for i in 1 2 3; do xargs stat -c %s < /tmp/l >/dev/null; done'
