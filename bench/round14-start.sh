#!/usr/bin/env bash
# Usage: round14-start.sh [n]  -- VM start (colima start / open -a Docker until docker info answers) n times per
# engine, alternating, each followed by 10 container starts; rows in start.csv. Both engines stopped at the end.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
. "$here/round14-lib.sh"
for i in $(seq "${1:-3}"); do
  power_check "start times $i" || exit 4
  vmm_down; krun_up "warm-$i"; ctr_start krun "warm-$i"; krun_down
  sleep 20
  vmm_up "warm-$i"; ctr_start vmm "warm-$i"; vmm_down
  sleep 20
done
