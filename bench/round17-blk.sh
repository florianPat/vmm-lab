#!/usr/bin/env bash
# Usage: round17-blk.sh trace [variant] | analyze | ab [runs]
# Round 17: why a guest 4 KiB write costs 16 us in the virtio-blk worker under fio randwrite+fsync but 4 us under
# MariaDB. Trace dylib: libkrun lab/round16 + results/round16/raw/stats.patch + results/round17/raw/trace.patch
# (built into results/round17/trace-lib by round16-blk-lib.sh). With KRUN_BLK_TRACE set it logs every write to the
# data disk (ts, offset, len, iovecs, host extent allocated before the write per SEEK_DATA, ns in writev) and every
# FLUSH (ts, ns).
# Write readahead: libkrun lab/round17-pwritev (KRUN_BLK_WRITE_RA_KB), dylib results/round17/ra-lib; ra-trace-lib is
# the same plus trace.patch. Variants: T trace-lib, TA ra-trace-lib off, TB ra-trace-lib with RA, A ra-lib off,
# B ra-lib with KRUN_BLK_WRITE_RA_KB=$RA_KB (default 256). Every boot starts with a cold host page cache for the data
# disk image (pwbench evict: msync MS_SYNC|MS_INVALIDATE with the VM stopped).
#   trace    one boot: fio volume run twice (fresh volume each), MariaDB 20k single INSERTs flush=1, filler
#            -> results/round17/raw/trace-<variant>.log, raw/trace-<variant>-phases.txt
#   analyze  [variant] -> results/round17/trace-<variant>.csv
#   ab       runs x (A, B) x (fio boot: fio cold then warm; db boot: MariaDB cold then warm), fresh boot each
#            -> results/round17/ab.csv
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
lab=$(cd "$here/.." && pwd)
r17=$lab/results/round17
export R14_RESULTS=$r17/raw
. "$here/round14-lib.sh"
img=~/.colima/_lima/_disks/colima-krun/datadisk
now() { python3 -c 'import time; print(int(time.time() * 1e6))'; }
RA_KB=${RA_KB:-256}
pwbench=$r17/raw/pwbench
[[ -x $pwbench ]] || cc -O2 -o "$pwbench" "$here/round17-pwbench.c" || exit 1
phases=/dev/null
phase() { echo "$1 $2 $(now)" >>"$phases"; }

up() { # variant label
  krun_down >/dev/null 2>&1
  "$pwbench" "$img" evict || exit 1
  local t=$r17/raw/trace-$1.log
  case $1 in
    T) rm -f "$t"; KRUN_LAB_LIB_DIR=$r17/trace-lib KRUN_BLK_TRACE=$t KRUN_BLK_TRACE_IMG=$img krun_up "$2" ;;
    TA) rm -f "$t"; KRUN_LAB_LIB_DIR=$r17/ra-trace-lib KRUN_BLK_WRITE_RA_KB=0 KRUN_BLK_TRACE=$t KRUN_BLK_TRACE_IMG=$img krun_up "$2" ;;
    TB) rm -f "$t"; KRUN_LAB_LIB_DIR=$r17/ra-trace-lib KRUN_BLK_WRITE_RA_KB=$RA_KB KRUN_BLK_TRACE=$t KRUN_BLK_TRACE_IMG=$img krun_up "$2" ;;
    A) KRUN_LAB_LIB_DIR=$r17/ra-lib KRUN_BLK_WRITE_RA_KB=0 krun_up "$2" ;;
    B) KRUN_LAB_LIB_DIR=$r17/ra-lib KRUN_BLK_WRITE_RA_KB=$RA_KB krun_up "$2" ;;
  esac || exit 1
  ps eww -p "$(pgrep -f 'krunkit.*colima-krun' | head -1)" | tr ' ' '\n' | grep -E '^KRUN_BLK' | grep -v TRACE | tr '\n' ' ' >&2; echo >&2
}

fio_vol() { # label: same job as round7-db.sh on a fresh named volume
  kdocker volume rm -f r17fio >/dev/null 2>&1; kdocker volume create r17fio >/dev/null
  kdocker run --rm -v r17fio:/d vmm-bench fio --name=f --directory=/d --rw=randwrite --bs=4k --size=32m --ioengine=sync \
    --fsync=1 --runtime="${2:-15}" --time_based --output-format=json 2>/dev/null | python3 -c "
import json, sys
j = json.load(sys.stdin)['jobs'][0]; w = j['write']; s = j.get('sync', {})
print('$1,fio_vol_iops,%.0f' % w['iops'])
print('$1,fio_vol_fsync_p50_us,%.1f' % (s['lat_ns']['percentile']['50.000000'] / 1000))
print('$1,fio_vol_fsync_p99_us,%.1f' % (s['lat_ns']['percentile']['99.000000'] / 1000))"
  kdocker volume rm r17fio >/dev/null
}

mariadb_single() { # label: 20k single-row INSERTs with innodb_flush_log_at_trx_commit=1, as round7-db.sh
  kdocker rm -f r17db >/dev/null 2>&1; kdocker volume rm -f r17db >/dev/null 2>&1
  kdocker run -d --name r17db -e MARIADB_ALLOW_EMPTY_ROOT_PASSWORD=1 -e MARIADB_DATABASE=test -v r17db:/var/lib/mysql \
    -v "$lab/inotify-test/r7data:/dump:ro" mariadb:10.11 --innodb-flush-log-at-trx-commit=1 >/dev/null
  for _ in $(seq 120); do kdocker exec r17db mariadb -e 'select 1' test >/dev/null 2>&1 && break; sleep 1; done
  sleep 2; phase start db
  local s e; s=$(mono)
  kdocker exec r17db sh -c "mariadb test < /dump/dump-single.sql"
  e=$(mono); phase end db
  echo "$1,mariadb_import_single_flush1_s,$(python3 -c "print('%.2f' % ($e - $s))")"
  kdocker rm -f r17db >/dev/null; kdocker volume rm r17db >/dev/null
}

case $1 in
trace)
  v=${2:-T}; phases=$r17/raw/trace-$v-phases.txt; rm -f "$phases"
  up "$v" "r17-trace-$v"
  for i in 1 2; do phase start "fio$i"; fio_vol "$v-fio$i"; phase end "fio$i"; done
  mariadb_single "$v"
  fio_vol filler 5 >/dev/null # pushes the last buffered trace lines out
  krun_down
  ;;
ab)
  for i in $(seq "${2:-3}"); do
    for v in A B; do
      up "$v" "r17-$v-fio-$i"
      fio_vol "$v-$i-cold" | tee -a "$r17/ab.csv"; fio_vol "$v-$i-warm" | tee -a "$r17/ab.csv"
      up "$v" "r17-$v-db-$i"
      mariadb_single "$v-$i-cold" | tee -a "$r17/ab.csv"; mariadb_single "$v-$i-warm" | tee -a "$r17/ab.csv"
    done
  done
  krun_down
  ;;
analyze)
  v=${2:-T}
  python3 - "$r17/raw/trace-$v.log" "$r17/raw/trace-$v-phases.txt" <<'EOF' | tee "$r17/trace-$v.csv"
import sys, statistics as st
ph = {}
for l in open(sys.argv[2]):
    se, name, ts = l.split(); ph.setdefault(name, {})[se] = int(ts)
W, F = [], []
for l in open(sys.argv[1]):
    p = l.rstrip().split(',')
    if p[0] == 'W' and len(p) == 7: W.append(tuple(map(int, p[1:])))
    elif p[0] == 'F' and len(p) == 3: F.append(tuple(map(int, p[1:])))
def q(v, f): v = sorted(v); return v[min(len(v) - 1, int(len(v) * f))] / 1000 if v else 0
def row(name, sel, k, v): print(f'{name},{sel},{k},{v}')
print('phase,selection,metric,value')
seen = set()  # pages touched earlier in the boot, across phases
for name, t in ph.items():
    if 'end' not in t: continue
    w = [x for x in W if t['start'] <= x[0] <= t['end']]
    f = [x for x in F if t['start'] <= x[0] <= t['end']]
    groups = {}
    for ts, off, ln, nb, alloc, ns in w:
        # 16 KiB host pages: first touch since boot (cold host page cache) vs touched before; partial vs whole pages
        pages = range(off >> 14, ((off + ln - 1) >> 14) + 1)
        new = any(p not in seen for p in pages); seen.update(pages)
        part = off % 16384 or (off + ln) % 16384
        for g in ('all', 'host_hole' if not alloc else 'host_allocated', 'len4k' if ln == 4096 else 'len_other',
                  ('partial_' if part else 'whole_') + ('newpage' if new else 'seenpage')):
            groups.setdefault(g, []).append(ns)
    for g, v in groups.items():
        row(name, g, 'n', len(v)); row(name, g, 'mean_us', '%.1f' % (st.mean(v) / 1000))
        row(name, g, 'sum_ms', '%.0f' % (sum(v) / 1e6))
        row(name, g, 'p50_us', '%.1f' % q(v, .5)); row(name, g, 'p99_us', '%.1f' % q(v, .99))
    if f: row(name, 'flush', 'n', len(f)); row(name, 'flush', 'mean_us', '%.1f' % (st.mean(x[1] for x in f) / 1000))
EOF
  ;;
esac
