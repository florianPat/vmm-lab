#!/usr/bin/env bash
# Usage: round10-lando.sh [runs]  lando-bench.sh against colima-krun, medians into results/round10/lando-median.csv
set -euo pipefail
. "$(dirname "$0")/round10-lib.sh"
n=${1:-3}
power_gate lando
for i in $(seq "$n"); do
  "$lab/bench/lando-bench.sh" colima-krun "krun-r10-$i" | tee "$r10/lando-krun-r10-$i.csv"
done
cat "$r10"/lando-krun-r10-[0-9].csv | python3 -c '
import sys, statistics, collections
d = collections.defaultdict(list)
for l in sys.stdin:
    _, t, v = l.strip().split(","); d[t].append(float(v))
for t, v in d.items(): print(f"krun-r10,{t},{statistics.median(v):.3f},{min(v):.3f},{max(v):.3f}")
' | tee "$r10/lando-median.csv"
