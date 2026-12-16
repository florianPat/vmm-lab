#!/usr/bin/env bash
# Usage: round16-blk.sh stats | ab [runs] | crash [n] [variant]
# Round 16: virtio-blk FLUSH coalescing and poll window (libkrun lab/round16-blk-flush, test dylib in
# results/round16/blk-lib, built by round16-blk-lib.sh). Variants: A installed lib/, B test lib, P test lib with
# KRUN_BLK_POLL_US=$POLL_US (default 50), S lab/round12 + request statistics (results/round16/blk-stats-lib).
#   stats  one boot with S: worker counters around fio volume randwrite+fsync and 5000 single INSERTs (flush=1)
#          -> results/round16/blk-stats.csv
#   ab     runs x (A, B, P) interleaved, fresh boot each: round7-db.sh (fio volume/bind, MariaDB flush=1/2)
#          -> results/round16/blk.csv; in the first run container starts x10 and round7-write.sh vol -> blk-sanity.csv
#   crash  n x: 4 writers in a container fsync numbered 4k records on a named volume and report each after its fsync;
#          krunkit is killed hard (its own PID) after a random number of reports; after a fresh boot every reported
#          record must be on the volume -> results/round16/blk-crash.csv
# Installed lib/ and the profile files are not changed; krun_up with no override restores the installed lib.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
lab=$(cd "$here/.." && pwd)
r16=${R16_DIR:-$lab/results/round16}
export R14_RESULTS=$r16/raw
. "$here/round14-lib.sh"
. "$here/app.sh"
POLL_US=${POLL_US:-50}

up() { # A|B|P|S
  case $1 in
    A) krun_up "r16-$1" ;;
    B) KRUN_LAB_LIB_DIR=$r16/blk-lib krun_up "r16-$1" ;;
    P) KRUN_LAB_LIB_DIR=$r16/blk-lib KRUN_BLK_POLL_US=$POLL_US krun_up "r16-$1" ;;
    X) krun_up "r16-$1" ;; # caller supplies KRUN_LAB_LIB_DIR / KRUN_BLK_* (round 19)
    S) rm -f "$r16"/raw/blkstats.*; KRUN_LAB_LIB_DIR=$r16/blk-stats-lib KRUN_BLK_STATS=$r16/raw/blkstats krun_up "r16-$1" ;;
  esac || return 1
  local pid; pid=$(krun_pid)
  echo "# $(date '+%T') $1: lib $(lsof -p "$pid" -Fn | sed -n 's/^n\(.*libkrun.*\)/\1/p' | head -1 | sed "s#$lab/##"); $(ps eww -p "$pid" | tr ' ' '\n' | grep '^KRUN_BLK' | tr '\n' ' ')" | tee -a "$r14/engine.log" >&2
}

fio_vol() { # label: same job as round7-db.sh on a fresh named volume
  kdocker volume rm -f r16fio >/dev/null 2>&1; kdocker volume create r16fio >/dev/null
  kdocker run --rm -v r16fio:/d vmm-bench fio --name=f --directory=/d --rw=randwrite --bs=4k --size=32m --ioengine=sync \
    --fsync=1 --runtime=15 --time_based --output-format=json 2>/dev/null | python3 -c "
import json, sys
j = json.load(sys.stdin)['jobs'][0]; w = j['write']; s = j.get('sync', {})
print('$1,fio_vol_ops,%d' % w['total_ios'])
print('$1,fio_vol_iops,%.0f' % w['iops'])
print('$1,fio_vol_fsync_p50_us,%.1f' % (s['lat_ns']['percentile']['50.000000'] / 1000))"
  kdocker volume rm r16fio >/dev/null
}

mariadb_single() { # hook: 5000 single-row INSERTs with innodb_flush_log_at_trx_commit=1, as round7-db.sh
  kdocker rm -f r16db >/dev/null 2>&1; kdocker volume rm -f r16db >/dev/null 2>&1
  kdocker run -d --name r16db -e MARIADB_ALLOW_EMPTY_ROOT_PASSWORD=1 -e MARIADB_DATABASE=test -v r16db:/var/lib/mysql \
    -v "$lab/inotify-test/r7data:/dump:ro" mariadb:10.11 --innodb-flush-log-at-trx-commit=1 >/dev/null
  for _ in $(seq 120); do kdocker exec r16db mariadb -e 'select 1' test >/dev/null 2>&1 && break; sleep 1; done
  sleep 2; "$1" pre_db
  local s e; s=$(mono)
  kdocker exec r16db sh -c "mariadb test < /dump/dump-single.sql"
  e=$(mono); echo "mariadb_import_single_flush1,$(python3 -c "print('%.2f' % ($e - $s))")"
  "$1" post_db
  kdocker rm -f r16db >/dev/null; kdocker volume rm r16db >/dev/null
}

stats_snap() { # step: one line per block device worker -> raw/blkstats.log
  local f; for f in "$r16"/raw/blkstats.*; do [[ -f $f ]] && echo "$1 dev${f##*.} $(cat "$f")"; done | tee -a "$r16/raw/blkstats.log"
}

if [[ $1 == stats ]]; then
  up S || exit 1
  kssh sh -c 'findmnt -no SOURCE,FSTYPE,OPTIONS -T /var/lib/docker; for d in /sys/block/vd*; do echo "$d fua=$(cat $d/queue/fua 2>/dev/null) wc=$(cat $d/queue/write_cache) mq=$(ls $d/mq | wc -l) sched=$(cat $d/queue/scheduler)"; done' | tee "$r16/raw/stats-guest.txt"
  stats_snap pre_fio
  fio_vol S | tee "$r16/raw/stats-fio.txt"
  stats_snap post_fio
  mariadb_single stats_snap | tee "$r16/raw/stats-db.txt"
  exit 0
fi

if [[ $1 == ab ]]; then
  runs=${2:-3}
  for i in $(seq "$runs"); do
    for v in ${VARIANTS:-A B P}; do
      power_check "r16 $v-$i" || exit 4
      up "$v" || exit 1
      l=$v; [[ $v == P ]] && l=P$POLL_US
      "$here/round7-db.sh" colima-krun "$l-$i" 2>>"$r16/raw/db.log" | tee -a "$r16/blk.csv"
      if [[ $i == 1 ]]; then # sanity: container starts (overlay on the data disk) and write-heavy jobs on a volume
        ctr_start krun "$l-$i" | sed "s/^krun,\([^,]*\),\([^,]*\),\([^,]*\),.*/\3,\1,\2/" | tee -a "$r16/blk-sanity.csv"
        "$here/round7-write.sh" colima-krun "$l-$i" vol 2>>"$r16/raw/write.log" | tee -a "$r16/blk-sanity.csv"
      fi
    done
  done
  exit 0
fi

if [[ $1 == crash ]]; then
  n=${2:-10} v=${3:-P}
  up "$v" || exit 1
  [[ -f $r16/blk-crash.csv ]] || echo "variant,iter,target,reported,acked_records,missing_acked,present_after_last_ack" >"$r16/blk-crash.csv"
  kdocker volume create r16crash >/dev/null
  for i in $(seq "$n"); do
    kdocker rm -f r16crash >/dev/null 2>&1
    kdocker run --rm -v r16crash:/d alpine sh -c 'rm -f /d/w*; sync' >/dev/null
    log=$r16/raw/crash-$i.log target=$((RANDOM % 3000 + 500))
    # Each writer pads one record per 4k block and reports it only after dd's fsync returned.
    kdocker run --name r16crash -v r16crash:/d alpine sh -c '
      for w in 0 1 2 3; do
        (i=0; while :; do printf "w%d %08d\n" $w $i | dd of=/d/w$w bs=4096 seek=$i count=1 conv=notrunc,sync,fsync 2>/dev/null || exit 1
                         echo "$w $i"; i=$((i+1)); done) &
      done; wait' >"$log" 2>&1 &
    client=$!
    for _ in $(seq 1200); do (( $(wc -l <"$log") >= target )) && break; sleep 0.05; done
    pid=$(krun_pid); [[ -n $pid ]] || exit 1
    kill -9 "$pid"
    wait "$client" 2>/dev/null
    acked=$(wc -l <"$log")
    up "$v" >/dev/null 2>&1 || up "$v" || exit 1
    kdocker rm -f r16crash >/dev/null 2>&1
    res=$(kdocker run --rm -v r16crash:/d alpine sh -c 'for w in 0 1 2 3; do tr -d "\000" </d/w$w 2>/dev/null; done' |
      python3 -c "
import sys, collections
acked = collections.defaultdict(lambda: -1)
for l in open('$log'):
    p = l.split()
    if len(p) == 2 and p[0].isdigit() and p[1].isdigit(): acked[int(p[0])] = max(acked[int(p[0])], int(p[1]))
have = collections.defaultdict(set)
for l in sys.stdin:
    p = l.split()
    if len(p) == 2 and p[0][0] == 'w': have[int(p[0][1:])].add(int(p[1]))
missing = sum(1 for w, m in acked.items() for r in range(m + 1) if r not in have[w])
extra = sum(len([r for r in have[w] if r > acked[w]]) for w in range(4))
print('%d,%d,%d' % (sum(m + 1 for m in acked.values()), missing, extra))")
    echo "$v,$i,$target,$acked,$res" | tee -a "$r16/blk-crash.csv"
  done
  kdocker volume rm r16crash >/dev/null
  exit 0
fi
echo "usage: $0 stats | ab [runs] | crash [n] [variant]" >&2; exit 2
