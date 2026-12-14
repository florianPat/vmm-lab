# Sourced by the weakmac-*.sh scripts: power gate, pinning of the VM processes to the efficiency cores.
lab=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
wres=$lab/results/weakmac
export PATH=$lab/bin:$lab/lima/_output/bin:$PATH
power_state() {
  echo "battery $(pmset -g batt | grep -o '[0-9]*%'), lowpowermode $(pmset -g | awk '/lowpowermode/{print $2}'), $(pmset -g batt | head -1 | sed "s/.*'\(.*\)'.*/\1/")"
}
power_gate() { # aborts the caller when low power mode is on or the battery is below 20 %
  local lp bat
  lp=$(pmset -g | awk '/lowpowermode/{print $2}'); bat=$(pmset -g batt | grep -o '[0-9]*%' | tr -d %)
  echo "# $(date '+%F %T') ${1:-}: $(power_state)" | tee -a "$wres/power.log" >&2
  if [[ $lp != 0 || $bat -lt 20 ]]; then echo "abort: lowpowermode $lp battery $bat" | tee -a "$wres/power.log" >&2; exit 3; fi
}
vm_pids() { # krun|vmm
  if [[ $1 == krun ]]; then
    pgrep -f 'bin/krunkit .*colima-krun'; pgrep -f 'colima-krun'; pgrep -f '\.colima/krun/'
  else
    pgrep -f '/Applications/Docker.app/Contents/'
  fi | sort -u
}
pin() { # krun|vmm: darwin background = efficiency cores only (darwin-bg also throttles disk I/O under contention)
  local p f=-b; [[ ${WEAK_PIN:-1} == 0 ]] && f=-B
  for p in $(vm_pids "$1"); do taskpolicy $f -p "$p"; done
  echo "# taskpolicy $f $1: $(vm_pids "$1" | tr '\n' ' ')" >&2
}
host_mem() { # MiB: anonymous, wired, compressor-occupied, file-backed (system wide)
  vm_stat | awk -F: '/Anonymous pages|wired down|occupied by compressor|File-backed pages/{gsub(/[ .]/,"",$2); printf "%s=%d ", $1, $2*16384/1048576}'
}
