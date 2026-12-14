#!/usr/bin/env bash
# Usage: vmm-run.sh <label>  -- the run-nolando.sh measurements that work on Docker Desktop (no parallel.sh),
# with the per-op latency tool in a privileged throwaway container.
set -euo pipefail
. "$(dirname "$0")/app.sh"
here=$(cd "$(dirname "$0")" && pwd)
lab=$here/.. res=$here/../results label=$1
d() { docker --context desktop-linux "$@"; }
d start $(d ps -aq --filter name="$APP") >/dev/null
d restart "$APP-apache-1" >/dev/null
"$here/micro.sh" desktop-linux "$label" | tee -a "$res/micro.csv"
"$here/bench-fs.sh" desktop-linux "$label" | tee -a "$res/knobs.csv"
"$here/pause-bench.sh" desktop-linux "$label" | tee -a "$res/pause.csv"
d run --rm --privileged -v "$lab/lat:/lat" -v "$lab/tools:/t:ro" alpine sh -c \
  'echo 3 > /proc/sys/vm/drop_caches; /t/lat-linux-arm64 /lat 20000' >"$res/lat-$label.txt"
grep -E 'getattr|open_close|open_read' "$res/lat-$label.txt"
d stop $(d ps -q --filter name="$APP") >/dev/null
