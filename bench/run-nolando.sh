#!/usr/bin/env bash
# Usage: [KRUN_*=...] run-nolando.sh <label>
# run-all.sh without Lando: restarts krun with the lab libkrun and the given knobs, starts the bench app's
# containers with docker, then runs micro, bench-fs, the after-pause requests, parallel load and latency.
set -euo pipefail
. "$(dirname "$0")/app.sh"
here=$(cd "$(dirname "$0")" && pwd)
res=$here/../results
label=$1
for _ in 1 2 3; do "$here/restart-krun.sh" lab >/dev/null 2>&1 && break; done
d() { docker --context colima-krun "$@"; }
d start $(d ps -aq --filter name="$APP") >/dev/null
d restart "$APP-apache-1" >/dev/null
"$here/micro.sh" colima-krun "$label" | tee -a "$res/micro.csv"
"$here/bench-fs.sh" colima-krun "$label" | tee -a "$res/knobs.csv"
"$here/pause-bench.sh" colima-krun "$label" | tee -a "$res/pause.csv"
"$here/parallel.sh" "$label" | tee -a "$res/parallel.csv"
"$here/lat.sh" "$label" >/dev/null && grep -E 'getattr|open_close|open_read' "$res/lat-$label.txt"
