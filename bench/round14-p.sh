#!/usr/bin/env bash
# Usage: round14-p.sh krun|vmm  -- round 14 blocks on the performance cores for one engine, the other one stopped:
# fresh VM start, 10 container starts, memory after boot, micro x3, read set x3 (round9-read.sh), memory after the
# read set, 10 min idle without containers (3 x 60 s idle CPU in minutes 7-10, memory at the end), write set x3
# (round9-write.sh), DB (round7-db.sh), HTTP (round7-http.sh), Lando x3 (lando-bench.sh). Results in results/round14.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
. "$here/app.sh"
. "$here/round14-lib.sh"
e=$1 ctx=$(ctx_of "$1") l=$1-p
export R9_RESULTS=$r14
proxy=landoproxyhyperion5000gandalfedition-proxy-1

power_check "block1 $e start" || exit 4
if [[ $e == krun ]]; then vmm_down; krun_up fresh; else krun_down; vmm_up fresh; fi
ctr_start "$e" fresh
sleep 30; mem_snap "$e" boot
lando_e "$e" start >"$r14/lando-start-$e.log" 2>&1; lando_check "lando start $e"

power_check "micro $e" || exit 4
for i in 1 2 3; do "$here/micro.sh" "$ctx" "$l-$i" | tee -a "$r14/micro.csv"; done

power_check "read $e" || exit 4
w0=$(date +%s)
MODES=normal "$here/round9-read.sh" "$e" "$l" 3
slept_since "$w0" && echo "# sleep during read $e: rerun needed" | tee -a "$r14/power.log"
mem_snap "$e" after_read

lando_e "$e" stop >>"$r14/lando-start-$e.log" 2>&1; lando_check "lando stop $e"
edocker "$e" stop "$proxy" >/dev/null 2>&1
echo "# $(date '+%T') idle $e, running containers: $(edocker "$e" ps --format '{{.Names}}' | tr '\n' ' ')" | tee -a "$r14/engine.log"
sleep 390
w0=$(date +%s)
for i in 1 2 3; do "$here/idle2.sh" "$e" "$e-idle-$i" 60 | tee -a "$r14/idle.csv"; done
slept_since "$w0" && echo "# sleep during idle $e: rerun needed" | tee -a "$r14/power.log"
sleep 20
mem_snap "$e" idle10

lando_e "$e" start >>"$r14/lando-start-$e.log" 2>&1; lando_check "lando start $e"
power_check "write $e" || exit 4
w0=$(date +%s)
MODES=normal "$here/round9-write.sh" "$e" "$l" 3
slept_since "$w0" && echo "# sleep during write $e: rerun needed" | tee -a "$r14/power.log"

power_check "db $e" || exit 4
"$here/round7-db.sh" "$ctx" "$l" 2>>"$r14/db-$e.log" | tee -a "$r14/db.csv"
power_check "http $e" || exit 4
"$here/round7-http.sh" "$ctx" "$l" 2>>"$r14/http-$e.log" | tee -a "$r14/http.csv"

power_check "lando $e" || exit 4
for i in 1 2 3; do
  LANDO_NORMAL_PROXY=1 LANDO_PROXY_BACKUP="$r14/backup/lando-proxy" "$here/lando-bench.sh" "$ctx" "$e-lando-$i" | tee -a "$r14/lando.csv"
  lando_check "lando-bench $e $i"
done
power_check "block1 $e done"
