#!/usr/bin/env bash
# Usage: longrun-snap.sh [PROFILE] [COLIMA_HOME]
# Appends one row for a running krun profile to results/longrun/snap.csv:
# time,profile,krunkit_pid,rss_mib,footprint_mib,open_fds,datadisk_mib,disk_mib,guest_used_mib,guest_cache_mib,guest_uptime_s,clock_offset_ms,usernet_procs,ac
set -u
profile=${1:-krun}
export COLIMA_HOME=${2:-$HOME/.colima}
out=$(cd "$(dirname "$0")/.." && pwd)/results/longrun/snap.csv
mkdir -p "$(dirname "$out")"
[[ -s $out ]] || echo time,profile,krunkit_pid,rss_mib,footprint_mib,open_fds,datadisk_mib,disk_mib,guest_used_mib,guest_cache_mib,guest_uptime_s,clock_offset_ms,usernet_procs,ac >"$out"

inst=$COLIMA_HOME/_lima/colima-$profile
pid=$(pgrep -f "krunkit.*$inst/krunkit-restful.sock" | head -1)
ac=$(pmset -g batt | grep -q "AC Power" && echo AC || echo battery)
usernet=$(pgrep -f 'limactl usernet' | wc -l | tr -d ' ')
if [[ -z $pid ]]; then
  echo "$(date +%FT%T),$profile,,,,,,,,,,,$usernet,$ac" >>"$out"
  exit 0
fi

rss=$(( $(ps -o rss= -p "$pid") / 1024 ))
fp=$(footprint -p "$pid" 2>/dev/null | sed -n 's/.*Footprint: \([0-9.]*\) \([MG]B\).*/\1 \2/p' | head -1 | awk '{print ($2 == "GB") ? $1 * 1024 : $1}')
fds=$(lsof -p "$pid" 2>/dev/null | tail -n +2 | wc -l | tr -d ' ')
# du counts allocated blocks, so a disk that never gives freed space back keeps growing here.
dd=$(( $(du -k "$COLIMA_HOME/_lima/_disks/colima-$profile/datadisk" | cut -f1) / 1024 ))
od=$(( $(du -k "$inst/disk" | cut -f1) / 1024 ))

colima=$(command -v colima)
t0=$(python3 -c 'import time; print(time.time())')
guest=$("$colima" ssh -p "$profile" -- sh -c 'date +%s.%N; free -m | awk "/Mem:/ {print \$3, \$6}"; cut -d. -f1 /proc/uptime' 2>/dev/null)
t1=$(python3 -c 'import time; print(time.time())')
read -r gtime <<<"$(sed -n 1p <<<"$guest")"
read -r gused gcache <<<"$(sed -n 2p <<<"$guest")"
gup=$(sed -n 3p <<<"$guest")
offset=$(python3 -c "print(round(($gtime - ($t0 + $t1) / 2) * 1000, 1))" 2>/dev/null)

echo "$(date +%FT%T),$profile,$pid,$rss,$fp,$fds,$dd,$od,$gused,$gcache,$gup,$offset,$usernet,$ac" >>"$out"
