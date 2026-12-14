#!/usr/bin/env bash
# Usage: round8-load.sh  -- the one host-load run of round 8 (round 7 item 6): round7-load.sh with 11 busy host
# processes, first Docker VMM, then krun (round 8 build, recommended config), Docker Desktop stopped during the krun
# part. Rows to results/round8/load.csv; afterwards no busy loop may be left.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
. "$here/round8-lib.sh"
"$here/round7-load.sh" vmm r8-load-vmm 11 2>&1 | tee -a "$r8/load.csv"
pgrep -fl 'while True: pass' && { echo "busy loops left after the VMM run" >&2; pkill -f 'while True: pass'; }
vmm_stop
krun_rec
"$here/round7-load.sh" krun r8-load-krun 11 2>&1 | tee -a "$r8/load.csv"
pgrep -fl 'while True: pass' && { echo "busy loops left after the krun run" >&2; pkill -f 'while True: pass'; }
echo "# busy loops left: $(pgrep -f 'while True: pass' | wc -l | tr -d ' ')"
