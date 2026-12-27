#!/bin/bash
# Usage: source krtest-env.sh; hang-tput.sh <label> [csv]   unloaded throughput of the docker socket path and the
# published-port forward, 3 rounds. Needs "hang-load.sh setup".
set -u
label=$1 csv=${2:-$OUT/tput.csv}
[[ -s $csv ]] || echo "label,round,exec_2g_s,exec_mb_s,exec_small_ms,ab_rps,ab_failed,ab_ka_rps" >"$csv"
now() { perl -MTime::HiRes=time -e 'printf "%.3f", time'; }
for r in 1 2 3; do
  t0=$(now); docker exec ld-out sh -c 'yes | head -c 2147483648' | wc -c >/dev/null; t1=$(now)
  for i in $(seq 20); do docker exec ld-out true; done; t2=$(now)
  ab=$(ab -q -n 5000 -c 50 http://127.0.0.1:28080/ 2>&1)
  ka=$(ab -q -k -n 20000 -c 20 http://127.0.0.1:28080/ 2>&1 | awk '/^Requests per/{print $4}')
  rps=$(awk '/^Requests per/{print $4}' <<<"$ab") failed=$(awk '/^Failed requests/{print $3}' <<<"$ab")
  echo "$label,$r,$(echo "$t1 - $t0" | bc),$(echo "2048 / ($t1 - $t0)" | bc),$(echo "($t2 - $t1) * 50" | bc),$rps,$failed,$ka" | tee -a "$csv"
done
