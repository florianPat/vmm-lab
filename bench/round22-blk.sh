#!/usr/bin/env bash
# Usage: round22-blk.sh ab [runs] | crash [n] | stop
# Round 22: guest FLUSH acknowledged without a host sync (libkrun lab/round22-noflush, KRUN_BLK_FLUSH=sync|none).
# Runs on a throw-away profile installed from the bundle (PROFILE, default krtest; context colima-$PROFILE), never on
# the daily profile. Every boot is a fresh krun-colima stop/start with KRUN_BLK_FLUSH in the start environment.
#   ab     runs x (sync, none) interleaved (AB_ORDER="none sync" reverses): fio 4k randwrite fsync=1 on a named volume (30 s), MariaDB 20k single-row
#          INSERTs with innodb_flush_log_at_trx_commit=1 and =2 -> results/round22/blk.csv
#   crash  n x (none): 4 writers report a record only after dd's fsync; krunkit is killed hard after a random number
#          of reports; after a fresh boot every reported record must be on the volume, then e2fsck -fn of the data
#          disk with Docker stopped -> results/round22/crash.csv
#   stop   (none): write 64 MiB on a volume, krun-colima stop, check krunkit.log for the exit sync line
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
lab=$(cd "$here/.." && pwd)
out=$lab/results/round22
mkdir -p "$out/raw"
profile=${PROFILE:-krtest}
ctx=colima-$profile
kc=$HOME/.krun-lab/bin/krun-colima
inst=$HOME/.krun-lab/home/_lima/colima-$profile
data=$lab/inotify-test/r7data
d() { docker --context "$ctx" "$@"; }
g() { "$kc" ssh -p "$profile" -- "$@"; }
mono() { python3 -c 'import time; print(time.monotonic())'; }
kpid() { pgrep -f "$inst/krunkit-restful.sock" | head -1; }

up() { # sync|none
  "$kc" stop -p "$profile" >>"$out/raw/start.log" 2>&1
  KRUN_BLK_FLUSH=$1 "$kc" start -p "$profile" >>"$out/raw/start.log" 2>&1 || return 1
  local pid; pid=$(kpid)
  echo "# $(date '+%T') $1: pid $pid $(ps -E -ww -p "$pid" -o command= | tr ' ' '\n' | grep '^KRUN_BLK' | sort | tr '\n' ' ')" |
    tee -a "$out/raw/engine.log" >&2
  ps -E -ww -p "$pid" -o command= | tr ' ' '\n' | grep -qx "KRUN_BLK_FLUSH=$1" || { echo "KRUN_BLK_FLUSH=$1 not in krunkit env" >&2; return 1; }
}

fio_vol() { # label
  d volume rm -f r22fio >/dev/null 2>&1; d volume create r22fio >/dev/null
  d run --rm -v r22fio:/d vmm-bench fio --name=f --directory=/d --rw=randwrite --bs=4k --size=32m --ioengine=sync \
    --fsync=1 --runtime=30 --time_based --output-format=json 2>/dev/null | python3 -c "
import json, sys
j = json.load(sys.stdin)['jobs'][0]; w = j['write']; s = j.get('sync', {})
print('$1,fio_vol_iops,%.0f' % w['iops'])
print('$1,fio_vol_fsync_p50_us,%.1f' % (s['lat_ns']['percentile']['50.000000'] / 1000))
print('$1,fio_vol_fsync_p99_us,%.1f' % (s['lat_ns']['percentile']['99.000000'] / 1000))"
  d volume rm r22fio >/dev/null
}

mariadb_single() { # label: same import as round7-db.sh (dump-single.sql, 20k autocommitted INSERTs)
  local flush s e
  for flush in 1 2; do
    d rm -f r22db >/dev/null 2>&1; d volume rm -f r22db >/dev/null 2>&1
    d run -d --name r22db -e MARIADB_ALLOW_EMPTY_ROOT_PASSWORD=1 -e MARIADB_DATABASE=test -v r22db:/var/lib/mysql \
      -v "$data:/dump:ro" mariadb:10.11 --innodb-flush-log-at-trx-commit=$flush >/dev/null
    for _ in $(seq 120); do d exec r22db mariadb -e 'select 1' test >/dev/null 2>&1 && break; sleep 1; done
    sleep 2
    s=$(mono); d exec r22db sh -c 'mariadb test < /dump/dump-single.sql'; e=$(mono)
    echo "$1,mariadb_single_flush$flush,$(python3 -c "print('%.2f' % ($e - $s))")"
    d rm -f r22db >/dev/null; d volume rm r22db >/dev/null
  done
}

prepare() {
  d build -q -t vmm-bench - >/dev/null <<'EOF'
FROM alpine:3.22
RUN apk add --no-cache fio
EOF
  d pull -q mariadb:10.11 >/dev/null
  d pull -q alpine:3 >/dev/null
}

data_dev() { g sh -c 'findmnt -no SOURCE -T /var/lib/docker | sed "s/\[.*//"'; }

case ${1:-} in
ab)
  prepare
  for i in $(seq "${2:-3}"); do
    for v in ${AB_ORDER:-sync none}; do
      up "$v" || exit 1
      sleep 20 # let boot-time I/O settle
      { fio_vol "$v"; mariadb_single "$v"; } | sed "s/^/$i,/" | tee -a "$out/blk.csv"
    done
  done ;;
crash)
  up none || exit 1
  prepare
  dev=$(data_dev); echo "# data disk $dev" >&2
  d volume create r22crash >/dev/null
  for i in $(seq "${2:-10}"); do
    d rm -f r22crash >/dev/null 2>&1
    d run --rm -v r22crash:/d alpine:3 sh -c 'rm -f /d/w*; sync' >/dev/null
    log=$out/raw/crash-$i.log target=$((RANDOM % 3000 + 500))
    d run --name r22crash -v r22crash:/d alpine:3 sh -c '
      for w in 0 1 2 3; do
        (i=0; while :; do printf "w%d %08d\n" $w $i | dd of=/d/w$w bs=4096 seek=$i count=1 conv=notrunc,sync,fsync 2>/dev/null || exit 1
                         echo "$w $i"; i=$((i+1)); done) &
      done; wait' >"$log" 2>&1 &
    client=$!
    for _ in $(seq 1200); do (($(wc -l <"$log") >= target)) && break; sleep 0.05; done
    pid=$(kpid); [[ -n $pid ]] || exit 1
    kill -9 "$pid"
    wait "$client" 2>/dev/null
    acked=$(wc -l <"$log" | tr -d " ")
    up none || exit 1
    replay=$(g sudo dmesg | grep -c "$(basename "$dev").*recovery complete")
    errs=$(g sudo dmesg | grep -ci 'EXT4-fs error\|EXT4-fs warning')
    d rm -f r22crash >/dev/null 2>&1
    res=$(d run --rm -v r22crash:/d alpine:3 sh -c 'for w in 0 1 2 3; do tr -d "\000" </d/w$w 2>/dev/null; done' |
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
print('%d,%d' % (sum(m + 1 for m in acked.values()), missing))")
    # e2fsck needs the disk unmounted: stop Docker and unmount every mount of the data disk.
    fsck=$(g sudo sh -c "systemctl stop docker.socket docker containerd >/dev/null 2>&1
      for m in \$(findmnt -rno TARGET -S $dev | sort -r); do umount \$m || umount -l \$m; done
      e2fsck -fn $dev >/tmp/fsck.log 2>&1; echo \$?; tail -1 /tmp/fsck.log" | tr '\n' ' ')
    echo "$i,$target,$acked,$res,$replay,$errs,$fsck" | tee -a "$out/crash.csv"
    up none || exit 1
  done
  d volume rm r22crash >/dev/null ;;
stop)
  up none || exit 1
  before=$(grep -c 'synced disk on exit' "$inst/krunkit.log")
  d run --rm -v r22stop:/d alpine:3 sh -c 'dd if=/dev/urandom of=/d/f bs=1M count=64 2>/dev/null && sync'
  s=$(mono); "$kc" stop -p "$profile" >>"$out/raw/start.log" 2>&1; e=$(mono)
  echo "stop_s $(python3 -c "print('%.2f' % ($e - $s))"), exit sync lines: $before -> $(grep -c 'synced disk on exit' "$inst/krunkit.log")"
  grep 'synced disk on exit\|failed to sync disk' "$inst/krunkit.log" | tail -3
  up none && d volume rm r22stop >/dev/null ;;
*) echo "usage: $0 ab [runs] | crash [n] | stop" >&2; exit 2 ;;
esac
