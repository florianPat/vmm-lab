# Sourced by the round7-*.sh scripts: power gate and the recommended krun configuration.
lab=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
r7=$lab/results/round7
export PATH=$lab/bin:$lab/lima/_output/bin:$PATH
power_state() {
  echo "battery $(pmset -g batt | grep -o '[0-9]*%'), $(pmset -g batt | head -1 | sed "s/.*'\(.*\)'.*/\1/"), lowpowermode $(pmset -g | awk '/lowpowermode/{print $2}')"
}
power_gate() { # below 20 % (R7_MIN_BATTERY) on battery: wait until AC power or above 30 %; abort if low power mode is on
  local bat
  while :; do
    bat=$(pmset -g batt | grep -o '[0-9]*%' | tr -d %)
    if pmset -g batt | grep -q "AC Power" || (( bat >= ${R7_MIN_BATTERY:-20} )); then break; fi
    echo "# $(date '+%F %T') ${1:-} waiting: $(power_state)" | tee -a "$r7/power.log" >&2
    until pmset -g batt | grep -q "AC Power" || (( $(pmset -g batt | grep -o '[0-9]*%' | tr -d %) > 30 )); do sleep 300; done
  done
  echo "# $(date '+%F %T') ${1:-}: $(power_state)" | tee -a "$r7/power.log" >&2
  if [[ $(pmset -g | awk '/lowpowermode/{print $2}') != 0 ]]; then echo "abort: low power mode on" | tee -a "$r7/power.log" >&2; exit 3; fi
}
# Recommended colleague config. KRUN_HALT_POLL_US=0 because restart-krun.sh defaults an unset variable to 50;
# libkrun treats 0 like unset (in-kernel HVF GIC, no halt polling).
krun_rec() {
  local _
  for _ in 1 2 3; do
    KRUN_HALT_POLL_US=0 KRUN_FS_NOTIFY=1 KRUN_FS_ATTR_TIMEOUT_MS=60000 KRUN_FS_ENTRY_TIMEOUT_MS=60000 \
      KRUN_FS_CACHE=always KRUN_FS_QUEUES=4 "$lab/bench/restart-krun.sh" lab >/dev/null 2>&1 && break
  done
  echo "# krun: $(grep -h 'lab virtio-fs knobs' ~/.colima/_lima/colima-krun/krunkit.log | tail -1 | sed 's/.*knobs/knobs/'); $(ps eww -p "$(pgrep -f 'bin/krunkit .*colima-krun' | head -1)" | tr ' ' '\n' | grep HALT); poll_us $(colima ssh -p krun -- cat /sys/module/virtiofs/parameters/poll_us)" >&2
}
