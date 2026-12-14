#!/usr/bin/env bash
# Round 6 idle CPU on battery (no low power mode): krun full config with and without halt polling, then
# Docker VMM, each with the bench containers running; krun windows add per-thread host CPU (tools/threadcpu.py)
# and the FSEvents rate under the home directory (tools/fsevcount).
set -uo pipefail
. "$(dirname "$0")/app.sh"
here=$(cd "$(dirname "$0")" && pwd)
lab=$here/.. res=$here/../results secs=${1:-1200}
export PATH=$lab/bin:$lab/lima/_output/bin:$PATH
out=$res/idle-r6.csv busy=$lab/busy-scratch
dd() { docker --context desktop-linux "$@"; }
dk() { docker --context colima-krun "$@"; }
power() {
  local lp bat
  lp=$(pmset -g | awk '/lowpowermode/{print $2}'); bat=$(pmset -g batt | grep -o '[0-9]*%' | tr -d %)
  echo "# $(date '+%F %T') $1: battery ${bat}%, lowpowermode $lp, $(pmset -g batt | head -1)" >>"$out"
  if [[ $lp != 0 || $bat -lt 30 ]]; then echo "abort: lowpowermode $lp battery $bat" | tee -a "$out"; exit 1; fi
}
krun_window() { # label [busy-dir]
  local pid; pid=$(pgrep -f 'bin/krunkit .*colima-krun' | head -1)
  power "$1"
  python3 "$lab/tools/threadcpu.py" "$pid" >/tmp/r6-t0.json
  "$lab/tools/fsevcount" "$HOME" "$secs" "$1-fsevents" >>"$out" &
  "$here/idle2.sh" krun "$1" "$secs" ${2:-} | grep -v host_thread >>"$out"
  python3 "$lab/tools/threadcpu.py" "$pid" >/tmp/r6-t1.json
  python3 "$lab/tools/threadcpu.py" diff /tmp/r6-t0.json /tmp/r6-t1.json "$secs" "$1" >>"$out"
  wait
}
start_krun() { # halt poll us
  KRUN_HALT_POLL_US=$1 KRUN_FS_NOTIFY=1 KRUN_FS_ATTR_TIMEOUT_MS=60000 KRUN_FS_ENTRY_TIMEOUT_MS=60000 \
    KRUN_FS_CACHE=always KRUN_FS_QUEUES=4 "$here/restart-krun.sh" lab >/dev/null 2>&1
  dk start $(dk ps -aq --filter name="$APP") >/dev/null
  sleep 60
}
start_krun 50
"$here/lat.sh" r6-halt50 >/dev/null
krun_window r6-idle-krun-halt50
krun_window r6-busy-krun-halt50 "$busy"
start_krun 0
"$here/lat.sh" r6-halt0 >/dev/null
krun_window r6-idle-krun-halt0
colima stop krun >/dev/null 2>&1
docker context use desktop-linux >/dev/null
dd start $(dd ps -aq --filter name="$APP") >/dev/null
sleep 60
power r6-idle-vmm; "$here/idle2.sh" vmm r6-idle-vmm "$secs" >>"$out"
power r6-busy-vmm; "$here/idle2.sh" vmm r6-busy-vmm "$secs" "$busy" >>"$out"
dd stop $(dd ps -q --filter name="$APP") >/dev/null
echo done
