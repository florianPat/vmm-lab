#!/usr/bin/env bash
# Usage: start-loop.sh <runs> <label>  (env as for restart-krun.sh)
# Starts the krun profile <runs> times and counts degraded starts caused by /run/host-services.
set -uo pipefail
lab=$(cd "$(dirname "$0")/.." && pwd)
out=$lab/results/start-loop-$2.csv
echo "run,ok,host_services_err,degraded,seconds" >"$out"
for i in $(seq 1 "$1"); do
  t0=$(date +%s)
  if "$lab/bench/restart-krun.sh" lab >/dev/null 2>&1; then ok=1; else ok=0; fi
  t1=$(date +%s)
  hs=$(grep -c "host-services/ssh-auth.sock': No such file" ~/.colima/_lima/colima-krun/ha.stderr.log 2>/dev/null)
  dg=$(grep -ci 'degraded' "$lab/results/last-start.log")
  echo "$i,$ok,$hs,$dg,$((t1-t0))" | tee -a "$out"
done
docker context use desktop-linux >/dev/null
