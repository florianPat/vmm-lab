#!/usr/bin/env bash
# Usage: round9-idle.sh <off|1|2> [seconds]  -- idle CPU as in idle-round6.sh: krun in the recommended config with
# that KRUN_FS_INLINE mode, bench containers running, 60 s settle, then idle2.sh plus per-thread host CPU
# (tools/threadcpu.py) over the window (default 600 s). No load. Rows go to results/round9/idle.csv.
set -uo pipefail
. "$(dirname "$0")/app.sh"
here=$(cd "$(dirname "$0")" && pwd)
. "$here/round9-lib.sh"
m=$1 secs=${2:-600} out=$r9/idle.csv
v=$m; [[ $m == off ]] && v=0
KRUN_FS_INLINE=$v krun_rec
docker --context colima-krun start "$APP-database-1" "$APP-redis-1" "$APP-php-1" "$APP-apache-1" >/dev/null
sleep 60
power_gate "idle $m"
pid=$(pgrep -f 'bin/krunkit .*colima-krun' | head -1)
python3 "$lab/tools/threadcpu.py" "$pid" >"$r9/idle-t0.json"
"$here/idle2.sh" krun "r9-idle-$m" "$secs" | grep -v host_thread >>"$out"
python3 "$lab/tools/threadcpu.py" "$pid" >"$r9/idle-t1.json"
python3 "$lab/tools/threadcpu.py" diff "$r9/idle-t0.json" "$r9/idle-t1.json" "$secs" "r9-idle-$m" >>"$out"
