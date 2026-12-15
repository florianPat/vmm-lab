#!/bin/bash
# Usage: round15-series.sh <label> [n=5]: one discarded warm-up start, then n timed starts (each preceded by a
# timed stop) into results/round15/start.csv and stop.csv.
. "$(dirname "$0")/round15-lib.sh"
krun_up15 "$1-warmup" >/dev/null
for i in $(seq 1 "${2:-5}"); do krun_up15 "$1-$i"; done
