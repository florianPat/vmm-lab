#!/usr/bin/env bash
# Round 6: FSEvents load from realistic host activity with krun (full config: notify, 60 s caches, 4 queues,
# halt polling). Per scenario: events under $HOME (tools/fsevcount), krunkit CPU per thread, and how long an
# in-place edit takes to reach a container meanwhile (tools/probe.py).
set -uo pipefail
. "$(dirname "$0")/app.sh"
here=$(cd "$(dirname "$0")" && pwd)
lab=$here/.. out=$here/../results/fsevents-r6.csv
export PATH=$lab/bin:$lab/lima/_output/bin:$PATH
dk() { docker --context colima-krun "$@"; }
KRUN_HALT_POLL_US=50 KRUN_FS_NOTIFY=1 KRUN_FS_ATTR_TIMEOUT_MS=60000 KRUN_FS_ENTRY_TIMEOUT_MS=60000 \
  KRUN_FS_CACHE=always KRUN_FS_QUEUES=4 "$here/restart-krun.sh" lab >/dev/null 2>&1
dk start $(dk ps -aq --filter name="$APP") >/dev/null
co=$lab/scratch-checkout; rm -rf "$co"; cp -c -R "$APP_DIR" "$co"
mkdir -p "$lab/inotify-test"
sleep 60
quiet() { # waits up to 10 min until fseventsd has caught up (< 50 events/s under $HOME)
  local i r bat
  bat=$(pmset -g batt | grep -o '[0-9]*%' | tr -d %)
  if [[ $bat -lt 30 || $(pmset -g | awk '/lowpowermode/{print $2}') != 0 ]]; then
    echo "abort: battery ${bat}% or low power mode" >>"$out"; colima stop krun >/dev/null 2>&1; exit 1
  fi
  for i in $(seq 60); do
    r=$("$lab/tools/fsevcount" "$HOME" 10 q | awk -F, '/other/{print $4}')
    [[ ${r%.*} -lt 50 ]] && return
  done
  echo "# fseventsd still busy (${r}/s)" >>"$out"
}
scenario() { # label seconds command...
  local label=$1 secs=$2 pid; shift 2
  quiet
  pid=$(pgrep -f 'bin/krunkit .*colima-krun' | head -1)
  echo "# $(date '+%F %T') $label: battery $(pmset -g batt | grep -o '[0-9]*%'), lowpowermode $(pmset -g | awk '/lowpowermode/{print $2}')" >>"$out"
  python3 "$lab/tools/threadcpu.py" "$pid" >/tmp/r6f-t0.json
  "$lab/tools/fsevcount" "$HOME" "$secs" "$label" >>"$out" &
  python3 "$lab/tools/probe.py" colima-krun "$lab/inotify-test" "$((secs - 10))" "$label" >>"$out" &
  sleep 5
  local t0=$SECONDS
  "$@" >/dev/null 2>&1
  echo "$label,command_s,$((SECONDS - t0))," >>"$out"
  wait
  python3 "$lab/tools/threadcpu.py" "$pid" >/tmp/r6f-t1.json
  python3 "$lab/tools/threadcpu.py" diff /tmp/r6f-t0.json /tmp/r6f-t1.json "$secs" "$label" >>"$out"
}
ide_cache() { # an IDE writing its index caches
  local d=$HOME/Library/Caches/vmm-lab-idx; mkdir -p "$d"
  python3 - "$d" <<'PY'
import os, sys
d = sys.argv[1]
for i in range(20000):
    sub = os.path.join(d, str(i % 200)); os.makedirs(sub, exist_ok=True)
    with open(os.path.join(sub, f"{i}.idx"), "wb") as f:
        f.write(os.urandom(4096))
PY
  rm -rf "$d"
}
install_like() { cp -R "$APP_DIR/app/cms/vendor" "$lab/scratch-install" && rm -rf "$lab/scratch-install"; }
# The clone is throwaway, so -f may drop its copy of the bench edits.
checkout() { git -C "$co" checkout -q -f feature/ddev && git -C "$co" checkout -q -f feature/env_file; }
scenario r6b-normal 600 true
scenario r6b-ide-cache 180 ide_cache
scenario r6b-install 180 install_like
scenario r6b-checkout 120 checkout
rm -rf "$co"
# Idle windows again, with fseventsd quiet: the first run followed the synthetic churn windows.
idle() { # label
  quiet
  local pid; pid=$(pgrep -f 'bin/krunkit .*colima-krun' | head -1)
  echo "# $(date '+%F %T') $1: battery $(pmset -g batt | grep -o '[0-9]*%'), lowpowermode $(pmset -g | awk '/lowpowermode/{print $2}')" >>"$out"
  python3 "$lab/tools/threadcpu.py" "$pid" >/tmp/r6f-t0.json
  "$lab/tools/fsevcount" "$HOME" 1200 "$1" >>"$out" &
  "$here/idle2.sh" krun "$1" 1200 | grep -v host_thread >>"$out"
  python3 "$lab/tools/threadcpu.py" "$pid" >/tmp/r6f-t1.json
  python3 "$lab/tools/threadcpu.py" diff /tmp/r6f-t0.json /tmp/r6f-t1.json 1200 "$1" >>"$out"
  wait
}
idle r6b-idle-krun-halt50
KRUN_HALT_POLL_US=0 KRUN_FS_NOTIFY=1 KRUN_FS_ATTR_TIMEOUT_MS=60000 KRUN_FS_ENTRY_TIMEOUT_MS=60000 \
  KRUN_FS_CACHE=always KRUN_FS_QUEUES=4 "$here/restart-krun.sh" lab >/dev/null 2>&1
dk start $(dk ps -aq --filter name="$APP") >/dev/null
sleep 60
idle r6b-idle-krun-halt0
colima stop krun >/dev/null 2>&1
docker context use desktop-linux >/dev/null
docker --context desktop-linux start $(docker --context desktop-linux ps -aq --filter name="$APP") >/dev/null
sleep 60
quiet
echo "# $(date '+%F %T') r6b-idle-vmm: battery $(pmset -g batt | grep -o '[0-9]*%')" >>"$out"
"$here/idle2.sh" vmm r6b-idle-vmm 1200 >>"$out"
docker --context desktop-linux stop $(docker --context desktop-linux ps -q --filter name="$APP") >/dev/null
echo done
