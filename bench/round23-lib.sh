# Sourced by the round23-*.sh scripts: the round 14 helpers with results in results/round23, a battery floor of 15 %
# and a pin that is re-applied and verified per step (round 18's pin ran once per block).
export R14_RESULTS
R14_RESULTS=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/results/round23
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/round14-lib.sh"
mkdir -p "$r14/raw"

batt_ok() { # logs the power state; non-zero below 15 % on battery
  echo "# $(date '+%F %T') $1: $(power_state)" >>"$r14/power.log"
  [[ $(power_src) == AC ]] || (( $(batt_pct) >= 15 ))
}

# Threads of all VM processes (re-resolved each call, so late processes count) with their scheduling priority:
# "pid comm pri" per thread; the docker CLI (matched by its --context colima-krun) is pinned but not counted. darwinbg threads show priority 4 in ps, or 0-3 while timeshare decay lowers a busy one.
vm_threads() {
  local p
  for p in $(vm_pids "$1"); do
    [[ $(ps -o comm= -p "$p") == docker ]] && continue
    ps -M -p "$p" 2>/dev/null | awk -v p="$p" -v c="$(ps -o comm= -p "$p" | sed 's#.*/##; s/ /_/g')" \
      'NR > 1 { pri = ($1 ~ /^[0-9]+$/) ? $4 : $6; sub(/[A-Za-z]+$/, "", pri); print p, c, pri }'
  done
}
# "procs threads not_bg" for the VM processes; offenders go to stderr.
pin_count() {
  vm_threads "$1" | awk '{ procs[$1] = 1; n++; if ($3 > 4) { bad++; print "#   not bg: " $0 > "/dev/stderr" } }
    END { print length(procs), n, bad + 0 }'
}
# Re-applies taskpolicy -b to every VM process and checks that all threads run at priority 4; three tries.
# Sets PIN="procs threads not_bg tries" and returns non-zero when threads stay outside background.
pin_verify() {
  local i c
  for i in 1 2 3; do
    pin "$1" on 2>/dev/null
    sleep 0.5
    c=$(pin_count "$1" 2>>"$r14/raw/pin-offenders.log")
    PIN="$c $i"
    [[ ${c##* } == 0 ]] && return 0
    echo "# $(date '+%T') $1 pin try $i: $c" >>"$r14/raw/pin-offenders.log"
  done
  return 1
}
# During a run, every 2 s: log "time procs threads not_bg" (offenders below it) to $2, then re-apply the pin, so
# processes or threads that appear or drop out of background mid-run are caught and pinned within 2 s (third
# argument "log": log only, no re-pin).
sampler_on() {
  local e=$1 log=$2 repin=${3:-pin}
  ( while :; do echo "$(date '+%T') $(pin_count "$e" 2>>"$log")" >>"$log"; [[ $repin == pin ]] && pin "$e" on 2>/dev/null; sleep 2; done ) &
  SAMPLER=$!
}
sampler_off() { kill "$SAMPLER" 2>/dev/null; wait "$SAMPLER" 2>/dev/null; }
