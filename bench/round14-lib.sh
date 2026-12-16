# Sourced by the round14-*.sh scripts: power and sleep checks, krun (install bundle settings) and Docker Desktop
# start/stop with start timing. Results in results/round14.
lab=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
export PATH=$lab/bin:$PATH
r14=${R14_RESULTS:-$lab/results/round14}
mkdir -p "$r14"
kdocker() { docker --context colima-krun "$@"; }
vdocker() { docker --context desktop-linux "$@"; }
kssh() { colima ssh -p krun -- "$@"; }
mono() { python3 -c 'import time; print(time.monotonic())'; }
krun_pid() { pgrep -f 'bin/krunkit .*colima-krun' | head -1; }
# The Docker VMM VM process: the Docker.app process with the largest RSS.
vmm_pid() { ps -o pid=,rss= -p "$(pgrep -f '/Applications/Docker.app/Contents/' | paste -sd, -)" 2>/dev/null | sort -k2 -n | tail -1 | awk '{print $1}'; }
power_src() { pmset -g batt | head -1 | grep -q 'AC Power' && echo AC || echo battery; }
batt_pct() { pmset -g batt | grep -o '[0-9]*%' | head -1 | tr -d %; }
power_state() { echo "$(power_src) $(batt_pct)% lowpower $(pmset -g | awk '/lowpowermode/{print $2}')"; }

# Sleep/Wake/DarkWake lines in the power log after epoch $1.
sleeps_since() {
  pmset -g log | awk -v t="$(date -r "$1" '+%Y-%m-%d %H:%M:%S')" '
    $4 ~ /^(Sleep|Wake|DarkWake)$/ && ($1 " " $2) >= t { print }'
}

# Logs the power state and sleeps since the last check. Below 30 % on battery: stop the running engine, poll every
# 10 min until AC or above 60 % (max 6 h), then start the engine again. Returns 4 when it never recovered.
last_check=$(cat "$r14/.last_check" 2>/dev/null || date +%s)
power_check() {
  local what=$1 now s
  now=$(date +%s)
  s=$(sleeps_since "$last_check")
  echo "# $(date '+%F %T') $what: $(power_state); sleeps since last check: $(printf '%s' "$s" | grep -c .)" | tee -a "$r14/power.log" >&2
  [[ -n $s ]] && echo "$s" | sed 's/^/#   /' | tee -a "$r14/power.log" >&2
  last_check=$now; echo "$now" >"$r14/.last_check"
  if [[ $(power_src) == battery ]] && (( $(batt_pct) < 30 )); then
    local eng=none i
    [[ -n $(krun_pid) ]] && eng=krun
    pgrep -f "/Applications/Docker.app/Contents/" >/dev/null && eng=vmm
    echo "# $(date '+%F %T') pause (battery $(batt_pct)%), stopping $eng" | tee -a "$r14/power.log" >&2
    [[ $eng == krun ]] && krun_down; [[ $eng == vmm ]] && vmm_down
    for i in $(seq 36); do
      sleep 600
      echo "# $(date '+%F %T') paused: $(power_state)" | tee -a "$r14/power.log" >&2
      if [[ $(power_src) == AC ]] || (( $(batt_pct) > 60 )); then break; fi
    done
    if [[ $(power_src) == battery ]] && (( $(batt_pct) <= 60 )); then return 4; fi
    [[ $eng == krun ]] && krun_up resume; [[ $eng == vmm ]] && vmm_up resume
    last_check=$(date +%s); echo "$last_check" >"$r14/.last_check"
  fi
  return 0
}

# Exits non-zero when a sleep happened since epoch $1 (the measurement window must be rerun).
slept_since() { [[ -n $(sleeps_since "$1" | grep -E ' (Sleep) ') ]]; }

# krun with exactly the settings of install/files/krunkit (the bundle), lab lib, notify agent.
krun_up() { # [label]: time from colima start until docker info answers -> start.csv
  local s e
  krun_down
  s=$(mono)
  KRUN_FS_NOTIFY=1 KRUN_FS_ATTR_TIMEOUT_MS=60000 KRUN_FS_ENTRY_TIMEOUT_MS=60000 KRUN_FS_CACHE=always \
    KRUN_FS_QUEUES=4 KRUN_BALLOON_REPLACE=1 "$lab/bench/restart-krun.sh" lab >"$r14/krun-start.log" 2>&1 ||
    { tail -5 "$r14/krun-start.log" >&2; return 1; }
  e=$(mono)
  echo "krun,vm_start_s,$(python3 -c "print('%.2f' % ($e - $s))"),${1:-},$(power_src)" | tee -a "$r14/start.csv"
  until kssh systemctl is-active -q krun-notify-agent 2>/dev/null; do sleep 1; done
  local pid; pid=$(krun_pid)
  echo "# krun: $(tail -1 "$r14/krun-start.log" | sed 's/.*knobs/knobs/'); env $(ps eww -p "$pid" | tr ' ' '\n' | grep -E '^KRUN_(HALT|FS_|BALLOON)' | grep -v SOCKET | sort | tr '\n' ' '); lib $(lsof -p "$pid" -Fn | sed -n 's/^n\(.*libkrun.*\)/\1/p' | head -1 | sed "s#$lab/##") $(shasum -a 256 "$lab/lib/libkrun.1.dylib" | cut -c1-8); poll_us $(kssh cat /sys/module/virtiofs/parameters/poll_us); $(kdocker info --format '{{.NCPU}} CPU {{.MemTotal}} B'); context $(docker context show)" | tee -a "$r14/engine.log" >&2
}
krun_down() {
  local _
  for _ in 1 2 3; do
    colima stop krun >/dev/null 2>&1 || true
    colima status krun >/dev/null 2>&1 || break
  done
}

vmm_up() { # [label]
  local s e _
  s=$(mono)
  open -a Docker
  for _ in $(seq 300); do vdocker info >/dev/null 2>&1 && break; sleep 0.5; done
  e=$(mono)
  echo "vmm,vm_start_s,$(python3 -c "print('%.2f' % ($e - $s))"),${1:-},$(power_src)" | tee -a "$r14/start.csv"
  echo "# vmm: $(vdocker info --format '{{.NCPU}} CPU {{.MemTotal}} B {{.OperatingSystem}} {{.ServerVersion}}'); vm pid $(vmm_pid) $(ps -o comm= -p "$(vmm_pid)"); running: $(vdocker ps --format '{{.Names}}' | wc -l | tr -d ' ') containers; context $(docker context show)" | tee -a "$r14/engine.log" >&2
}
vmm_down() {
  osascript -e 'quit app "Docker"' >/dev/null 2>&1
  local _
  for _ in $(seq 120); do
    pgrep -f '/Applications/Docker.app/Contents/' >/dev/null || return 0
    # The dashboard (a separate "Docker Desktop" app) can outlive the backend after quitting "Docker".
    vdocker info >/dev/null 2>&1 || osascript -e 'quit app "Docker Desktop"' >/dev/null 2>&1
    sleep 1
  done
  echo "# Docker Desktop still has processes after 120 s" >&2
}

# Python host load on the efficiency cores (round 10): separate processes, killed by PID.
loadpids=()
load_on() {
  local i
  for i in 1 2 3 4 5 6; do
    taskpolicy -c background python3 -c 'x = i = 0
while True:
    x += i; i += 1' &
    loadpids+=($!)
  done
  echo "# $(date '+%T') host load on: ${loadpids[*]}" >&2
}
load_off() {
  [[ ${#loadpids[@]} -gt 0 ]] || return 0
  kill "${loadpids[@]}" 2>/dev/null
  wait "${loadpids[@]}" 2>/dev/null
  echo "# $(date '+%T') host load off" >&2
  loadpids=()
}

# Round 9 pinning: darwin background on the already running VM processes (efficiency cores, throttled disk I/O).
vm_pids() { # krun|vmm
  if [[ $1 == krun ]]; then
    { pgrep -f 'bin/krunkit .*colima-krun'; pgrep -f 'colima-krun'; pgrep -f '\.colima/krun/'; } | sort -u
  else
    pgrep -f '/Applications/Docker.app/Contents/' | sort -u
  fi
}
pin() { # krun|vmm on|off
  local p f=-b; [[ $2 == off ]] && f=-B
  for p in $(vm_pids "$1"); do taskpolicy $f -p "$p" 2>/dev/null; done
  echo "# $(date '+%T') taskpolicy $f $1" >&2
}

ctx_of() { [[ $1 == krun ]] && echo colima-krun || echo desktop-linux; }
# Engine dispatch for the round14-*.sh scripts; round18-lib.sh redefines them with a third engine.
eng_up() { if [[ $1 == krun ]]; then vmm_down; krun_up "${@:2}"; else krun_down; vmm_up "${@:2}"; fi; }
eng_down() { if [[ $1 == krun ]]; then krun_down; else vmm_down; fi; }
all_down() { krun_down; vmm_down; }
eng_pid() { if [[ $1 == krun ]]; then krun_pid; else vmm_pid; fi; }
guest_free() { if [[ $1 == krun ]]; then kssh free -m; else vdocker run --rm alpine free -m; fi; }
edocker() { docker --context "$(ctx_of "$1")" "${@:2}"; }

# VM process RSS and footprint (MiB) and guest used/buff-cache/free (MiB) -> mem.csv: engine,step,rss,footprint,used,buff,free[,host_used],power
# Host memory in use (MiB): active + wired + compressor. Docker VMM's guest RAM does not show in its process footprint.
host_used() { vm_stat | awk -F: '/Pages active/ {a=$2} /Pages wired down/ {w=$2} /occupied by compressor/ {c=$2} END {printf "%d", (a + w + c) * 16384 / 1048576}'; }
mem_snap() { # engine step
  local pid rss fp g
  pid=$(eng_pid "$1"); g=$(guest_free "$1" | awk '/^Mem:/ {print $3","$6","$4}')
  rss=$(($(ps -o rss= -p "$pid") / 1024))
  fp=$(footprint -p "$pid" 2>/dev/null | sed -n 's/.*Footprint: \([0-9.]*\) \([MG]B\).*/\1 \2/p' | head -1 | awk '{print ($2 == "GB") ? $1 * 1024 : $1}')
  echo "$1,$2,$rss,$fp,$g,$(host_used),$(power_src)" | tee -a "$r14/${MEM_CSV:-mem.csv}"
}

ctr_start() { # engine label: docker run --rm alpine true x10 -> start.csv (median, min, max)
  local i s v=()
  edocker "$1" run --rm alpine true >/dev/null # image check, not timed
  for i in $(seq 10); do s=$(mono); edocker "$1" run --rm alpine true; v+=("$(python3 -c "print('%.3f' % ($(mono) - $s))")"); done
  echo "# $1 container starts: ${v[*]}" >>"$r14/engine.log"
  printf '%s\n' "${v[@]}" | python3 -c "
import sys, statistics; v = [float(x) for x in sys.stdin]
print('$1,ctr_start_median_s,%.3f,$2,$(power_src)\n$1,ctr_start_min_s,%.3f,$2,$(power_src)\n$1,ctr_start_max_s,%.3f,$2,$(power_src)' % (statistics.median(v), min(v), max(v)))" | tee -a "$r14/start.csv"
}

# Lando in the bench app with Lando's normal proxy cache and ports (only one engine runs at a time).
lando_e() { LANDO_NORMAL_PROXY=1 LANDO_PROXY_BACKUP="$r14/backup/lando-proxy" "$lab/bench/lando-on.sh" "$(ctx_of "$1")" "${@:2}"; }
lando_check() { # restores proxyCache and proxy/*.yml from the backup when they changed
  if ! (cd ~/.lando && shasum cache/proxyCache* proxy/*.yml | cmp -s - "$r14/backup/lando.sha"); then
    echo "# $(date '+%F %T') lando proxy files changed after ${1:-}, restored" | tee -a "$r14/power.log" >&2
    cp -p "$r14"/backup/lando-proxy/proxy-*.yml ~/.lando/proxy/
    cp -p "$r14"/backup/lando-cache/proxyCache* ~/.lando/cache/
  fi
}

# Runs "$@" in its own process group; after <cap> seconds kills the group and the containers that appeared meanwhile.
# Prints the wall time; returns 124 when capped.
capped_step() { # engine cap cmd...
  local eng=$1 cap=$2 pre s pid rc=0 new; shift 2
  pre=$(edocker "$eng" ps -q | sort)
  s=$(mono)
  set -m; "$@" & pid=$!; set +m
  while kill -0 "$pid" 2>/dev/null; do
    if python3 -c "import sys; sys.exit(0 if $(mono) - $s > $cap else 1)"; then
      kill -TERM -- -"$pid" 2>/dev/null; sleep 2; kill -KILL -- -"$pid" 2>/dev/null; rc=124
      new=$(comm -13 <(echo "$pre") <(edocker "$eng" ps -q | sort))
      [[ -n $new ]] && edocker "$eng" kill $new >/dev/null 2>&1
      [[ $eng == krun ]] && kssh sudo pkill -f lat-linux-arm64
      edocker "$eng" exec "$APP-php-1" sh -c 'pkill -f "php -n -r" || true' 2>/dev/null
      break
    fi
    sleep 1
  done
  [[ $rc == 0 ]] && { wait "$pid"; rc=$?; }
  STEP_SECS=$(python3 -c "print('%.1f' % ($(mono) - $s))")
  return $rc
}
