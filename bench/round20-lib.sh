# Sourced by the round20-*.sh scripts: krun with the install bundle settings (lab lib, notify agent, 4 queues), but
# KRUN_FS_* from the caller's environment win; never changes the active docker context. Results in results/round20.
lab=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
r20=$lab/results/round20
mkdir -p "$r20/raw"
export PATH=$lab/bin:$lab/lima/_output/bin:$PATH
kssh() { colima ssh -p krun -- "$@"; }
krun_pid() { pgrep -f 'krunkit .*colima-krun/krunkit-restful' | head -1; }
idle_s() { ioreg -c IOHIDSystem | awk '/HIDIdleTime/ {print int($NF/1000000000); exit}'; }
quiet_or_stop() { # block name: stop when the owner is active, on battery or past 09:00
  local why=
  pmset -g batt | head -1 | grep -q 'AC Power' || why="battery"
  (( $(idle_s) < 120 )) && why+=" user active (idle $(idle_s) s)"
  (( 10#$(date +%H%M) >= 900 )) && why+=" past 09:00"
  echo "# $(date '+%F %T') $1: idle $(idle_s) s, $(pmset -g batt | head -1 | sed "s/.*'\(.*\)'.*/\1/")${why:+, STOP:$why}" | tee -a "$r20/raw/quiet.log" >&2
  [[ -z $why ]]
}
krun_down() {
  local _
  for _ in 1 2 3; do
    colima stop krun >/dev/null 2>&1 || true
    colima status krun >/dev/null 2>&1 || break
  done
  [[ -f $r20/raw/colima.yaml ]] && cp -p "$r20/raw/colima.yaml" ~/.colima/krun/colima.yaml
}
krun_up() { # label
  krun_down
  cp -p ~/.colima/krun/colima.yaml "$r20/raw/colima.yaml"
  DYLD_LIBRARY_PATH=$lab/lib KRUN_LAB_LIB=$lab/lib PATH=$lab/notify-bin:$PATH KRUN_HALT_POLL_US=0 \
    KRUN_FS_NOTIFY=1 KRUN_FS_ATTR_TIMEOUT_MS=${KRUN_FS_ATTR_TIMEOUT_MS:-60000} \
    KRUN_FS_ENTRY_TIMEOUT_MS=${KRUN_FS_ENTRY_TIMEOUT_MS:-60000} KRUN_FS_CACHE=${KRUN_FS_CACHE:-always} \
    KRUN_FS_QUEUES=4 KRUN_BALLOON_REPLACE=1 \
    colima start krun --activate=false >"$r20/raw/last-start.log" 2>&1 || { tail -5 "$r20/raw/last-start.log" >&2; return 1; }
  docker --context colima-krun info >/dev/null
  until kssh systemctl is-active -q krun-notify-agent 2>/dev/null; do sleep 1; done
  local lib knobs
  lib=$(lsof -p "$(krun_pid)" -Fn | sed -n 's/^n\(.*libkrun.*\)/\1/p' | head -1)
  knobs=$(ps eww -p "$(krun_pid)" | tr ' ' '\n' | grep -E '^KRUN_(FS_|HALT|BALLOON)' | grep -v SOCKET | sort | tr '\n' ' ')
  [[ $lib == "$lab/lib/"* ]] || { echo "krun $1: not the lab libkrun ($lib)" >&2; return 1; }
  echo "# $(date '+%T') krun $1: $knobs; lib $(shasum -a 256 "$lab/lib/libkrun.1.dylib" | cut -c1-8); poll_us $(kssh cat /sys/module/virtiofs/parameters/poll_us); kernel $(kssh uname -r); context $(docker context show)" | tee -a "$r20/raw/engine.log" >&2
}
