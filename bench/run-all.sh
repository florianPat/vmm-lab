#!/usr/bin/env bash
# Usage: [KRUN_*=...] run-all.sh <label>
# Restarts krun with the lab libkrun and the given knobs, then runs micro, bench-fs, the app workload
# and the after-pause requests.
set -euo pipefail
. "$(dirname "$0")/app.sh"
here=$(cd "$(dirname "$0")" && pwd)
res=$here/../results
label=$1
for _ in 1 2 3; do "$here/restart-krun.sh" lab >/dev/null 2>&1 && break; done
"$here/lando-on.sh" colima-krun start >/dev/null 2>&1
docker --context colima-krun restart "$APP-apache-1" >/dev/null
"$here/micro.sh" colima-krun "$label" | tee -a "$res/micro.csv"
"$here/bench-fs.sh" colima-krun "$label" | tee -a "$res/knobs.csv"
"$here/lando-bench.sh" colima-krun "$label" | tee "$res/lando-$label.csv"
"$here/pause-bench.sh" colima-krun "$label" | tee -a "$res/pause.csv"
