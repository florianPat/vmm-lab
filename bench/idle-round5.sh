#!/usr/bin/env bash
# Round 5 idle CPU: Docker VMM and krun (poll 50 + notify + 4 queues), each idle and with host file churn.
set -uo pipefail
. "$(dirname "$0")/app.sh"
here=$(cd "$(dirname "$0")" && pwd)
lab=$here/.. res=$here/../results secs=${1:-1200}
export PATH=$lab/bin:$lab/lima/_output/bin:$PATH
busy=$lab/busy-scratch
dd() { docker --context desktop-linux "$@"; }
dk() { docker --context colima-krun "$@"; }
dd start $(dd ps -aq --filter name="$APP") >/dev/null
sleep 60
"$here/idle2.sh" vmm r5-idle-vmm "$secs" | tee -a "$res/idle-r5.csv"
"$here/idle2.sh" vmm r5-busy-vmm "$secs" "$busy" | tee -a "$res/idle-r5.csv"
dd stop $(dd ps -q --filter name="$APP") >/dev/null
KRUN_FS_NOTIFY=1 KRUN_FS_ATTR_TIMEOUT_MS=60000 KRUN_FS_ENTRY_TIMEOUT_MS=60000 KRUN_FS_CACHE=always KRUN_FS_QUEUES=4 \
  "$here/restart-krun.sh" lab >/dev/null 2>&1
dk start $(dk ps -aq --filter name="$APP") >/dev/null
sleep 60
"$here/idle2.sh" krun r5-idle-krun "$secs" | tee -a "$res/idle-r5.csv"
"$here/idle2.sh" krun r5-busy-krun "$secs" "$busy" | tee -a "$res/idle-r5.csv"
docker context use desktop-linux >/dev/null
echo done
