#!/usr/bin/env bash
# Usage: [KRUN_FS_*=...] [KRUN_FS_NOTIFY=1] restart-krun.sh lab|brew [colima start options, e.g. --cpu 6 --memory 12]
# Restarts the colima "krun" profile with the lab libkrun (lab) or the Homebrew one (brew).
set -euo pipefail
lab=$(cd "$(dirname "$0")/.." && pwd)
export PATH=$lab/bin:$lab/lima/_output/bin:$PATH
for _ in 1 2 3; do
  colima stop krun >/dev/null 2>&1 || true
  colima status krun >/dev/null 2>&1 || break
done
if [[ $1 == lab ]]; then
  lib=${KRUN_LAB_LIB_DIR:-$lab/lib}; export DYLD_LIBRARY_PATH=$lib KRUN_LAB_LIB=$lib
  # Halt polling stays off unless asked for (round 8): it collapses the share when E-cores are oversubscribed.
  export KRUN_HALT_POLL_US=${KRUN_HALT_POLL_US-0}
fi
if [[ ${KRUN_FS_NOTIFY:-} == 1 ]]; then
  export PATH=$lab/notify-bin:$PATH
fi
colima start krun "${@:2}" >"$lab/results/last-start.log" 2>&1 || { tail -5 "$lab/results/last-start.log"; exit 1; }
docker context use colima-krun >/dev/null
docker --context colima-krun info >/dev/null
grep -h 'lab virtio-fs knobs' ~/.colima/_lima/colima-krun/krunkit.log 2>/dev/null | tail -1 || echo "brew libkrun (no lab knobs)"
