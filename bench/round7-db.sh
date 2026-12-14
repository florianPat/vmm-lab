#!/usr/bin/env bash
# Usage: round7-db.sh <docker-context> <label>
# fsync cost on a named volume (virtio-blk) and on the bind mount: fio 4k random writes with fsync after each,
# then mariadb:10.11 imports of the synthetic dumps in inotify-test/r7data (200k rows in 1000-row INSERTs, and
# 20k single-row autocommitted INSERTs) with innodb_flush_log_at_trx_commit=1 and =2. CSV: label,test,value
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
. "$here/round7-lib.sh"
ctx=$1 label=$2
data=$lab/inotify-test/r7data
d() { docker --context "$ctx" "$@"; }
mono() { python3 -c 'import time; print(time.monotonic())'; }
fio_run() { # name mount
  d run --rm -v "$2:/d" vmm-bench fio --name=f --directory=/d --rw=randwrite --bs=4k --size=32m --ioengine=sync \
    --fsync=1 --runtime=15 --time_based --output-format=json 2>/dev/null | python3 -c "
import json, sys
j = json.load(sys.stdin)['jobs'][0]; w = j['write']; s = j.get('sync', {})
print('$label,fio_$1_iops,%.0f' % w['iops'])
print('$label,fio_$1_write_clat_p50_us,%.1f' % (w['clat_ns']['percentile']['50.000000'] / 1000))
print('$label,fio_$1_fsync_p50_us,%.1f' % (s['lat_ns']['percentile']['50.000000'] / 1000))
print('$label,fio_$1_fsync_p99_us,%.1f' % (s['lat_ns']['percentile']['99.000000'] / 1000))"
}
d volume rm -f r7fio >/dev/null 2>&1; d volume create r7fio >/dev/null
fio_run vol r7fio
d volume rm r7fio >/dev/null
mkdir -p "$lab/inotify-test/r7fio"; fio_run bind "$lab/inotify-test/r7fio"; rm -rf "$lab/inotify-test/r7fio"
for flush in 1 2; do
  d rm -f r7db >/dev/null 2>&1; d volume rm -f r7db >/dev/null 2>&1
  d run -d --name r7db -e MARIADB_ALLOW_EMPTY_ROOT_PASSWORD=1 -e MARIADB_DATABASE=test -v r7db:/var/lib/mysql \
    -v "$data:/dump:ro" mariadb:10.11 --innodb-flush-log-at-trx-commit=$flush >/dev/null
  for _ in $(seq 120); do d exec r7db mariadb -e 'select 1' test >/dev/null 2>&1 && break; sleep 1; done
  sleep 2
  for dump in extended single; do
    s=$(mono)
    d exec r7db sh -c "mariadb test < /dump/dump-$dump.sql"
    e=$(mono)
    echo "$label,mariadb_import_${dump}_flush$flush,$(python3 -c "print('%.2f' % ($e - $s))")"
  done
  echo "$label,mariadb_rows_flush$flush,$(d exec r7db mariadb -N -e 'select count(*) from customer' test)"
  d rm -f r7db >/dev/null; d volume rm r7db >/dev/null
done
