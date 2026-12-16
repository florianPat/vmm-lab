#!/usr/bin/env bash
# Usage: [R14_ENGINES="krun vmm"] round14-start.sh [n]  -- VM start (colima start / open -a Docker until docker info answers) n times per
# engine, alternating, each followed by 10 container starts; rows in start.csv. Both engines stopped at the end.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
. "$here/${R14_LIB:-round14-lib.sh}"
for i in $(seq "${1:-3}"); do
  power_check "start times $i" || exit 4
  for en in ${R14_ENGINES:-krun vmm}; do
    eng_up "$en" "warm-$i"; ctr_start "$en" "warm-$i"; eng_down "$en"
    sleep 20
  done
done
