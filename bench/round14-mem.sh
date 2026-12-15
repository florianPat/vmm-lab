#!/usr/bin/env bash
# Usage: round14-mem.sh krun|vmm  -- memory with host-wide use: host baseline with no engine, fresh VM, after boot, after
# one read set (round9-read.sh), 10 min idle without containers (idle CPU 3 x 60 s in minutes 7-10, rows <engine>-idle0-N in idle.csv). Rows engine,step,rss,footprint,used,buff,free,host_used,power
# in mem-host.csv.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
. "$here/app.sh"
. "$here/round14-lib.sh"
e=$1; export MEM_CSV=mem-host.csv R9_RESULTS=$r14/memrun
mkdir -p "$R9_RESULTS"
power_check "mem $e" || exit 4
krun_down; vmm_down; sleep 60
echo "none,baseline_$e,,,,,,$(host_used),$(power_src)" | tee -a "$r14/$MEM_CSV"
w0=$(date +%s)
if [[ $e == krun ]]; then krun_up mem; else vmm_up mem; fi
sleep 30; mem_snap "$e" boot
lando_e "$e" start >>"$r14/lando-start-$e.log" 2>&1; lando_check "lando start mem $e"
MODES=normal "$here/round9-read.sh" "$e" "$e-mem" 1 >/dev/null 2>&1
mem_snap "$e" after_read
lando_e "$e" stop >>"$r14/lando-start-$e.log" 2>&1; lando_check "lando stop mem $e"
edocker "$e" stop landoproxyhyperion5000gandalfedition-proxy-1 >/dev/null 2>&1
# Containers still running (always-restart ones of the user) are stopped for the idle window and started again after.
others=$(edocker "$e" ps -q)
[[ -n $others ]] && edocker "$e" stop $others >/dev/null
echo "# $(date '+%T') mem/idle $e: stopped $(echo $others | wc -w | tr -d ' ') running containers, now running: $(edocker "$e" ps -q | wc -l | tr -d ' ')" | tee -a "$r14/engine.log"
sleep 390
for i in 1 2 3; do "$here/idle2.sh" "$e" "$e-idle0-$i" 60 | tee -a "$r14/idle.csv"; done
sleep 20; mem_snap "$e" idle10
[[ -n $others ]] && edocker "$e" start $others >/dev/null
slept_since "$w0" && echo "# sleep during mem $e: rerun needed" | tee -a "$r14/power.log"
