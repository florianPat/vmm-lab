#!/usr/bin/env bash
# Usage: round20-final.sh  -- the last krun boots of round 20. wb: KRUN_FS_WRITEBACK=1 (attr/entry 60 s): round20-wb.sh,
# round20-write.sh bind x2, round20-notify.sh (path reader). default: round20-wb.sh, round20-write.sh vol x3, one
# traced round20-write.sh bind run (FUSE requests per step -> results/round20/ops.csv). Rows -> results/round20/final.csv.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
. "$here/round20-lib.sh"
out=$r20/final.csv
quiet_or_stop "final wb" || { krun_down; exit 3; }
KRUN_FS_WRITEBACK=1 krun_up wb || exit 1
"$here/round20-wb.sh" wb | tee -a "$out"
for i in 1 2; do "$here/round20-write.sh" bind wb | tee -a "$out"; done
"$here/round20-notify.sh" wb | tee -a "$out"
quiet_or_stop "final default" || { krun_down; exit 3; }
krun_up default || exit 1
"$here/round20-wb.sh" default | tee -a "$out"
for i in 1 2 3; do "$here/round20-write.sh" vol vol | tee -a "$out"; done
colima ssh -p krun -- sudo bash "$lab/bench/round20-trace.sh" setup
TRACE=$r20/ops.csv "$here/round20-write.sh" bind traced | tee -a "$out"
krun_down
