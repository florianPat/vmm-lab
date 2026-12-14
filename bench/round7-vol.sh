#!/usr/bin/env bash
# Usage: round7-vol.sh <docker-context> <label> bind|vol
# The round 5 file benchmarks (bench-fs tests and the php micro tests) on the bind-mounted corpus or on a copy of
# it in the named volume r7corpus (ext4 on virtio-blk inside the VM). Both run in fresh containers the same way.
# CSV: label,test,seconds
set -uo pipefail
. "$(dirname "$0")/app.sh"
here=$(cd "$(dirname "$0")" && pwd)
. "$here/round7-lib.sh"
ctx=$1 label=$2 kind=$3
php=$PHP_IMAGE
d() { docker --context "$ctx" "$@"; }
if [[ $kind == vol ]]; then
  if ! d run --rm -v r7corpus:/v vmm-bench test -e /v/.complete; then
    d volume rm -f r7corpus >/dev/null 2>&1
    d run --rm -v "$lab/corpus/cms:/src:ro" -v "$APP_DIR/app/api:/api:ro" -v r7corpus:/v vmm-bench sh -c \
      'cp -a /src/. /v/ && mkdir -p /v/.api && cp -a /api/composer.json /api/src /v/.api/ && touch /v/.complete'
  fi
  src=r7corpus api=r7corpus apipath=/src/.api
else
  src=$lab/corpus/cms api=$APP_DIR/app/api apipath=/api
fi
mono() { python3 -c 'import time; print(time.monotonic())'; }
t() {
  local name=$1 s e; shift
  s=$(mono)
  d run --rm -v "$src:/src:ro" vmm-bench sh -c "$*" >/dev/null
  e=$(mono)
  echo "$label,$name,$(python3 -c "print('%.2f' % ($e - $s))")"
}
d run --rm --privileged --pid=host vmm-bench sh -c 'sync; echo 3 > /proc/sys/vm/drop_caches'
t find_cold 'find /src -type f -printf "%s\n" | wc -l'
t find_warm 'find /src -type f -printf "%s\n" | wc -l'
t grep_warm 'rg -c --no-ignore -t php namespace /src | wc -l'
t php_like_stat_10k 'find /src/vendor -name "*.php" | head -10000 > /tmp/l; for i in 1 2 3; do xargs stat -c %s < /tmp/l >/dev/null; done'
mounts=(-v "$src:/src:ro"); [[ $kind == bind ]] && mounts+=(-v "$api:/api:ro")
d run --rm "${mounts[@]}" -v "$lab/tools:/t:ro" "$php" php -n /t/r7micro.php "$label" "$apipath"
