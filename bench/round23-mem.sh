#!/usr/bin/env bash
# Usage: round23-mem.sh krun|vmm  -- idle memory after a defined workload: both engines down, host baseline, the engine
# started fresh, 60 s boot, then the round 16 read workload without the bench app (bench-fs.sh plus a tar of the whole
# cms corpus, which fills the guest page cache) and 10 min idle. At boot, after the workload (idle 0) and after 5 and
# 10 min: RSS, footprint headline, headline with --vmObjectDirty, phys_footprint (MiB) of the VM process, host in use
# (active + wired + compressor) and guest used/buff-cache/free. Rows: mem.csv.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
. "$here/round23-lib.sh"
e=$1 ctx=$(ctx_of "$1")
batt_ok "mem $e start" || exit 4
mib() { awk '{print ($2 == "GB") ? int($1 * 1024) : ($2 == "KB") ? int($1 / 1024) : int($1)}'; }
snap() { # step
  local pid f v g
  pid=$(eng_pid "$e")
  f=$(footprint -p "$pid" --noCategories 2>/dev/null)
  v=$(footprint -p "$pid" --noCategories --vmObjectDirty 2>/dev/null | sed -n 's/.*Footprint: \([0-9.]*\) \([KMG]B\).*/\1 \2/p' | mib)
  g=$(edocker "$e" run --rm vmm-bench free -m | awk '/^Mem:/ {print $3","$6","$4}')
  echo "$e,$1,$(date +%T),$(ps -o comm= -p "$pid" | sed 's#.*/##'),$(($(ps -o rss= -p "$pid") / 1024)),$(sed -n 's/.*Footprint: \([0-9.]*\) \([KMG]B\).*/\1 \2/p' <<<"$f" | mib),$v,$(sed -n 's/.*phys_footprint: \([0-9.]*\) \([KMG]B\).*/\1 \2/p' <<<"$f" | mib),$(host_used),$base,$g,$(power_src),$(batt_pct)" | tee -a "$r14/mem.csv"
  footprint -p "$pid" >"$r14/raw/footprint-$e-$1.txt" 2>&1
}
[[ -s $r14/mem.csv ]] || echo "engine,step,time,proc,rss_mib,footprint_headline_mib,footprint_vmobject_mib,phys_footprint_mib,host_used_mib,host_baseline_mib,guest_used_mib,guest_buff_mib,guest_free_mib,power,batt" >"$r14/mem.csv"
all_down
sleep 30
base=$(for _ in 1 2 3; do host_used; echo; sleep 10; done | sort -n | sed -n 2p)
w0=$(date +%s)
eng_up "$e" mem
sleep 60
snap boot
"$here/bench-fs.sh" "$ctx" "$e-mem" >>"$r14/raw/mem-bench-fs.csv"
bytes=$(edocker "$e" run --rm -v "$lab/corpus/cms:/src:ro" vmm-bench sh -c 'tar cf - -C /src . | wc -c')
echo "$e ${bytes:-none}" >>"$r14/raw/mem-tar-bytes.txt"
# A workload that silently did not run leaves the page cache empty and makes the idle rows look good.
[[ ${bytes:-0} -gt 1000000 ]] || { echo "# mem $e: workload did not run (tar bytes ${bytes:-none})" | tee -a "$r14/power.log"; exit 3; }
i0=$(date +%s)
snap idle_0min
sleep $((i0 + 300 - $(date +%s))); snap idle_5min
sleep $((i0 + 600 - $(date +%s))); snap idle_10min
echo "# mem $e: containers $(edocker "$e" ps --format '{{.Names}}' | sort | tr '\n' ' ')" >>"$r14/engine.log"
batt_ok "mem $e end"
slept_since "$w0" && { echo "# sleep during mem $e: rerun needed" | tee -a "$r14/power.log"; exit 1; }
exit 0
