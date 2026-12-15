#!/usr/bin/env bash
# Usage: round14b-mem.sh  -- why krun keeps ~1 GiB after idle: fresh VM, one read set in the bench app (as round 14),
# containers stopped (running ones started again at the end), then steps with a 60 s settle each: idle, the mem-trim
# service run by hand, drop_caches, compact_memory, 2 GiB anon allocated and freed. Per step krunkit RSS/footprint,
# host in use, guest MemFree/Cached/AnonPages. Guest facts (balloon features, page reporting order, timer state,
# memory.stat) in results/round14b/mem-diag.md source data raw/mem-guest.txt. Rows: mem.csv
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
. "$here/round14b-lib.sh"
CSV=mem.csv
g=$r14/raw/mem-guest.txt
snap() { # step
  local pid fp m
  pid=$(krun_pid)
  fp=$(footprint -p "$pid" 2>/dev/null | sed -n 's/.*Footprint: \([0-9.]*\) \([MG]B\).*/\1 \2/p' | head -1 | awk '{print ($2 == "GB") ? $1 * 1024 : $1}')
  m=$(kssh awk '/^(MemFree|Cached|AnonPages):/ {printf "%d ", $2 / 1024}' /proc/meminfo)
  row "krun mem $1 $(($(ps -o rss= -p "$pid") / 1024)) $fp $(host_used) $m"
}
guest() { echo "== $1"; kssh sh -c "$2" 2>&1; } >>"$g"

krun_up mem-diag
sleep 30; echo "engine,label,step,rss,footprint,host_used,guest_free,guest_cached,guest_anon" >>"$r14/$CSV"; snap boot
lando_e krun start >"$r14/raw/lando-start-mem.log" 2>&1; lando_check "lando start mem"
R9_RESULTS=$r14/raw/memrun MODES=normal "$here/round9-read.sh" krun krun-mem 1 >/dev/null 2>&1
snap after_read
lando_e krun stop >>"$r14/raw/lando-start-mem.log" 2>&1; lando_check "lando stop mem"
kdocker stop landoproxyhyperion5000gandalfedition-proxy-1 >/dev/null 2>&1
others=$(kdocker ps -q)
[[ -n $others ]] && kdocker stop $others >/dev/null
echo "# $(date '+%T') mem-diag: stopped $(echo $others | wc -w | tr -d ' ') running containers" | tee -a "$r14/engine.log"
: >"$g"
guest balloon 'for d in /sys/bus/virtio/devices/*; do echo "$d device=$(cat $d/device) features=$(cat $d/features) driver=$(basename $(readlink $d/driver))"; done'
guest page_reporting 'cat /sys/module/page_reporting/parameters/page_reporting_order 2>&1; { zcat /proc/config.gz 2>/dev/null || cat /boot/config-$(uname -r); } | grep -E "PAGE_REPORTING|BALLOON|TRANSPARENT_HUGEPAGE=|COMPACTION"'
guest vmstat 'grep -E "^(compact_|thp_|pgfree|nr_free_pages|balloon)" /proc/vmstat'
guest buddyinfo 'cat /proc/buddyinfo'
guest timer 'systemctl list-timers krun-mem-trim.timer --no-pager; journalctl -u krun-mem-trim --no-pager -b | tail -5; cat /proc/loadavg; uptime'
guest free 'free -m'
guest memstat_root 'grep -E "^(anon|file|shmem|slab|kernel) " /sys/fs/cgroup/memory.stat'
guest memstat_system 'grep -E "^(anon|file|shmem) " /sys/fs/cgroup/system.slice/memory.stat; for c in docker.service containerd.service; do echo "-- $c"; grep -E "^(anon|file) " /sys/fs/cgroup/system.slice/$c/memory.stat; done'
sleep 60; snap idle_1min
guest timer_after 'cat /proc/loadavg; journalctl -u krun-mem-trim --no-pager -b | tail -3'
kssh sudo systemctl start krun-mem-trim; sleep 60; snap mem_trim
kssh sudo sysctl -q vm.drop_caches=3; sleep 60; snap drop_caches
guest buddyinfo_after_drop 'cat /proc/buddyinfo'
kssh sudo sysctl -q vm.compact_memory=1; sleep 60; snap compact_memory
guest buddyinfo_after_compact 'cat /proc/buddyinfo; grep -E "^compact_" /proc/vmstat'
kssh python3 -c 'b = bytearray(2 << 30); [b.__setitem__(i, 1) for i in range(0, len(b), 4096)]' ; sleep 60; snap anon_2g_freed
kssh sudo sysctl -q vm.compact_memory=1; sleep 60; snap anon_2g_compact
guest free_end 'free -m; cat /proc/buddyinfo'
[[ -n $others ]] && kdocker start $others >/dev/null
echo "# $(date '+%T') mem-diag: started $(echo $others | wc -w | tr -d ' ') containers again" | tee -a "$r14/engine.log"
grep -iE 'balloon|reclaim|report' ~/.colima/_lima/colima-krun/krunkit.log | tail -20 >"$r14/raw/mem-krunkit-balloon.txt"
echo "# krunkit.log balloon lines: $(wc -l <"$r14/raw/mem-krunkit-balloon.txt")" | tee -a "$r14/engine.log"
