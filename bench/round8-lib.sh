# Sourced by the round8-*.sh scripts: power gate, recommended krun config, E-core pinning.
lab=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
r8=$lab/results/round8
mkdir -p "$r8"
export PATH=$lab/bin:$lab/lima/_output/bin:$PATH
power_state() {
  echo "battery $(pmset -g batt | grep -o '[0-9]*%'), $(pmset -g batt | head -1 | sed "s/.*'\(.*\)'.*/\1/"), lowpowermode $(pmset -g | awk '/lowpowermode/{print $2}')"
}
power_gate() { # on battery below 20 %: wait until AC power returns; abort if low power mode is on
  while ! pmset -g batt | grep -q "AC Power" && (( $(pmset -g batt | grep -o '[0-9]*%' | tr -d %) < 20 )); do
    echo "# $(date '+%F %T') ${1:-} waiting for AC: $(power_state)" | tee -a "$r8/power.log" >&2
    sleep 120
  done
  echo "# $(date '+%F %T') ${1:-}: $(power_state)" >>"$r8/power.log"
  if [[ $(pmset -g | awk '/lowpowermode/{print $2}') != 0 ]]; then echo "abort: low power mode on" | tee -a "$r8/power.log" >&2; exit 3; fi
}
krun_rec() { # recommended colleague config; extra KRUN_* variables in the caller's environment pass through
  local _
  for _ in 1 2 3; do
    KRUN_HALT_POLL_US=0 KRUN_FS_NOTIFY=1 KRUN_FS_ATTR_TIMEOUT_MS=60000 KRUN_FS_ENTRY_TIMEOUT_MS=60000 \
      KRUN_FS_CACHE=always KRUN_FS_QUEUES=4 "$lab/bench/restart-krun.sh" lab >/dev/null 2>&1 && break
  done
  until colima ssh -p krun -- systemctl is-active -q krun-notify-agent 2>/dev/null; do sleep 1; done
  echo "# krun: $(grep -h 'lab virtio-fs knobs' ~/.colima/_lima/colima-krun/krunkit.log | tail -1 | sed 's/.*knobs/knobs/'); $(ps eww -p "$(pgrep -f 'bin/krunkit .*colima-krun' | head -1)" | tr ' ' '\n' | grep -E '^KRUN_(HALT|FS_PROFILE|FS_WRITEBACK)' | tr '\n' ' '); poll_us $(colima ssh -p krun -- cat /sys/module/virtiofs/parameters/poll_us)" >&2
}
vm_pids() { # krun|vmm
  if [[ $1 == krun ]]; then
    { pgrep -f 'bin/krunkit .*colima-krun'; pgrep -f 'colima-krun'; pgrep -f '\.colima/krun/'; } | sort -u
  else
    pgrep -f '/Applications/Docker.app/Contents/' | sort -u
  fi
}
pin() { # krun|vmm on|off: darwin background confines the VM processes to the efficiency cores
  local p f=-b; [[ $2 == off ]] && f=-B
  for p in $(vm_pids "$1"); do taskpolicy $f -p "$p" 2>/dev/null; done
  echo "# taskpolicy $f $1" >&2
}
vmm_stop() { docker desktop stop >/dev/null 2>&1; while pgrep -f 'com.docker.virtualization|Docker Sailor|com.docker.krun' >/dev/null; do sleep 2; done; }
vmm_start() {
  docker desktop start >/dev/null 2>&1
  for _ in $(seq 150); do docker --context desktop-linux info >/dev/null 2>&1 && break; sleep 2; done
  docker context use desktop-linux >/dev/null
}
