#!/usr/bin/env bash
# Usage: round19-blk.sh inline [runs] | halt [runs] | crash [n]
# Round 19: named-volume fsync writes. Fresh boot per variant and run, variants interleaved.
#   inline  A = installed lib/ (round 17), I = results/round19/inline-lib (libkrun lab/round19-blk) with
#           KRUN_BLK_INLINE=1 (virtio-blk requests served on the notifying vCPU thread). Per boot: round7-db.sh
#           (fio volume/bind, MariaDB flush=1/2), then a mixed load: 5 x cold find+cat of 20k files plus tools/lat on
#           a bind mount, alone and again while fio randwrite+fsync runs on a named volume (20 s) -> results/round19/inline.csv
#   halt    H0/H20/H50 = installed lib/ with KRUN_HALT_POLL_US=0/20/50 (>0 also selects the userspace GIC). Per
#           boot: 60 s idle CPU (idle2.sh), then round7-db.sh -> results/round19/halt.csv
#   crash   round16-blk.sh crash with variant I -> results/round19/blk-crash.csv
# Stops before the next boot when the user is active (HID idle < 120 s), after 08:45, or off AC power.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
lab=$(cd "$here/.." && pwd)
r19=$lab/results/round19
export R14_RESULTS=$r19/raw
. "$here/round14-lib.sh"
inline_lib=$r19/inline-lib

quiet() {
  local idle; idle=$(ioreg -c IOHIDSystem | awk '/HIDIdleTime/ {print int($NF/1000000000); exit}')
  if ((idle < 120)) || ((10#$(date +%H%M) >= 845)) || [[ $(power_src) != AC ]]; then
    echo "# $(date '+%T') stop: idle ${idle}s, $(power_state)" | tee -a "$r19/raw/engine.log" >&2
    return 1
  fi
}

up() { # variant
  krun_down
  case $1 in
    A) krun_up "r19-$1" ;;
    I) KRUN_LAB_LIB_DIR=$inline_lib KRUN_BLK_INLINE=1 krun_up "r19-$1" ;;
    H*) KRUN_HALT_POLL_US=${1#H} krun_up "r19-$1" ;;
  esac || return 1
  local pid; pid=$(krun_pid)
  echo "# $(date '+%T') $1: lib $(lsof -p "$pid" -Fn | sed -n 's/^n\(.*libkrun.*\)/\1/p' | head -1 | sed "s#$lab/##"); $(ps eww -p "$pid" | tr ' ' '\n' | grep -E '^KRUN_(BLK|HALT)' | tr '\n' ' ')" | tee -a "$r14/engine.log" >&2
}

files_bind() { # label: file-heavy bind mount load: 5 x (drop caches, find+cat 20k files cold), then tools/lat
  kdocker run --rm --privileged -v "$lab/corpus/cms:/c:ro" -v "$lab/lat:/lat" -v "$lab/tools:/t:ro" alpine:3 sh -c '
    for i in 1 2 3 4 5; do echo 3 > /proc/sys/vm/drop_caches; time sh -c "find /c/vendor -type f | head -20000 | xargs cat >/dev/null"; done
    /t/lat-linux-arm64 /lat 20000' 2>&1 | python3 -c "
import re, statistics, sys
t, lat = [], {}
for l in sys.stdin:
    m = re.match(r'real\s+(\d+)m\s*([\d.]+)s', l)
    if m: t.append(60 * int(m.group(1)) + float(m.group(2)))
    m = re.match(r'(getattr|open_close)\s.*p50=\s*([\d.]+).*p99=\s*([\d.]+)', l)
    if m: lat[m.group(1)] = m.groups()[1:]
print('$1,findcat_median_s,%.2f' % statistics.median(t)); print('$1,findcat_max_s,%.2f' % max(t))
for k, (p50, p99) in lat.items(): print('$1,%s_p50_us,%s' % (k, p50)); print('$1,%s_p99_us,%s' % (k, p99))"
}

mixed() { # label: file-heavy bind mount load alone, then while fio randwrite+fsync runs on a named volume
  files_bind "$1,files_solo"
  kdocker volume rm -f r19fio >/dev/null 2>&1; kdocker volume create r19fio >/dev/null
  kdocker run --rm -v r19fio:/d vmm-bench fio --name=f --directory=/d --rw=randwrite --bs=4k --size=32m \
    --ioengine=sync --fsync=1 --runtime=20 --time_based --output-format=json 2>/dev/null >"$r19/raw/mixed-fio.json" &
  local fio=$!
  sleep 3
  files_bind "$1,files_fio"
  wait "$fio"
  python3 -c "
import json; j = json.load(open('$r19/raw/mixed-fio.json'))['jobs'][0]
print('$1,fio_mixed,iops,%.0f' % j['write']['iops'])
print('$1,fio_mixed,fsync_p99_us,%.1f' % (j['sync']['lat_ns']['percentile']['99.000000'] / 1000))"
  kdocker volume rm r19fio >/dev/null
}

db() { # label: round7-db.sh lines label,test,value -> label,db,test,value
  "$here/round7-db.sh" colima-krun "$1" | sed 's/^\([^,]*\),/\1,db,/'
}

mkdir -p "$r19/raw"
case ${1:-} in
  inline)
    csv=$r19/inline.csv; [[ -s $csv ]] || echo label,group,metric,value >"$csv"
    for i in $(seq "${2:-3}"); do
      for v in A I; do
        quiet || break 2
        up "$v" || exit 1
        { db "$v-$i"; mixed "$v-$i"; } | tee -a "$csv"
      done
    done ;;
  halt)
    csv=$r19/halt.csv; [[ -s $csv ]] || echo label,group,metric,value >"$csv"
    for i in $(seq "${2:-3}"); do
      for v in H0 H20 H50; do
        quiet || break 2
        up "$v" || exit 1
        sleep 30
        "$here/idle2.sh" krun "$v-$i" 60 | awk -F, '$2 ~ /_total$/ {print $1 ",idle," $2 "_pct," $4}' | tee -a "$csv"
        db "$v-$i" | tee -a "$csv"
      done
    done ;;
  crash)
    quiet || exit 0
    krun_down
    R16_DIR=$r19 KRUN_LAB_LIB_DIR=$inline_lib KRUN_BLK_INLINE=1 "$here/round16-blk.sh" crash "${2:-10}" X ;;
  *) echo "usage: $0 inline [runs] | halt [runs] | crash [n]" >&2; exit 2 ;;
esac
krun_down
