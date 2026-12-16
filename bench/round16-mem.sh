#!/usr/bin/env bash
# Usage: round16-mem.sh [profile]  -- idle memory of an install-bundle profile (default krmem) with krun-mem-trim and
# KRUN_BALLOON_REPLACE: VM restarted, the round 14 read set without the bench app (lat, bench-fs.sh) plus one tar of
# the whole corpus (fills ~2 GiB page cache, more than round 14's ~1 GiB), then 15 min idle sampled every 30 s.
# Per sample krunkit RSS/footprint (per process, not skewed by other host activity), host in use (noisy),
# guest free/meminfo, free 2 MiB blocks from buddyinfo, compaction counters and krun-mem-trim runs.
# Rows: results/round16/mem.csv (B=1: results/round16/mem-floor.csv, manual trim, drop_caches, compact_memory).
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
lab=$(cd "$here/.." && pwd)
p=${1:-krmem}
out=$lab/results/round16 raw=$lab/results/round16/raw
mkdir -p "$raw"
kc() { "$HOME/.krun-lab/bin/krun-colima" "$@"; }
kssh() { kc ssh -p "$p" -- "$@"; }
kpid() { pgrep -f "krunkit-bin .*colima-$p/" | head -1; }
host_used() { vm_stat | awk -F: '/Pages active/ {a=$2} /Pages wired down/ {w=$2} /occupied by compressor/ {c=$2} END {printf "%d", (a + w + c) * 16384 / 1048576}'; }
fp() { footprint -p "$1" 2>/dev/null | sed -n 's/.*Footprint: \([0-9.]*\) \([MG]B\).*/\1 \2/p' | head -1 | awk '{printf "%d", ($2 == "GB") ? $1 * 1024 : $1}'; }
# load5,used,free_m,memfree,cached,anon,free_2m_blocks,nr_free_pages,compact_migrate_scanned,trim_runs (MiB unless named)
guest() {
  kssh bash -s <<'EOF'
read -r _ l5 _ </proc/loadavg
u=$(free -m | awk '/^Mem:/ {print $3 "," $4}')
m=$(awk '/^(MemFree|Cached|AnonPages):/ {printf "%d,", $2 / 1024}' /proc/meminfo)
b=$(awk '{for (o = 9; o <= NF - 5; o++) s += $(o + 5) * 2 ^ (o - 9)} END {print s}' /proc/buddyinfo)
v=$(awk '/^nr_free_pages / {f = $2} /^compact_migrate_scanned / {c = $2} END {print f "," c}' /proc/vmstat)
t=$(journalctl -b -u krun-mem-trim.service -o cat --no-pager 2>/dev/null | grep -c '^Starting')
echo "$l5,$u,$m$b,$v,$t"
EOF
}
snap() { # csv step
  local pid; pid=$(kpid)
  echo "$(date +%s),$2,$(($(ps -o rss= -p "$pid") / 1024)),$(fp "$pid"),$(host_used),$(guest)" | tee -a "$out/$1"
}
hdr=epoch,step,rss,footprint,host_used,load5,used,free,memfree,cached,anon,free_2m_blocks,nr_free_pages,compact_migrate_scanned,trim_runs

if [[ ${B:-0} == 1 ]]; then
  echo "$hdr" >>"$out/mem-floor.csv"
  snap mem-floor.csv before
  kssh sudo systemctl start krun-mem-trim; sleep 60; snap mem-floor.csv mem_trim
  kssh sudo sysctl -q vm.drop_caches=3; sleep 60; snap mem-floor.csv drop_caches
  kssh sudo sysctl -q vm.compact_memory=1; sleep 60; snap mem-floor.csv compact_memory
  kssh cat /proc/buddyinfo >"$raw/buddyinfo-floor.txt"
  exit 0
fi

kc stop -p "$p" >"$raw/restart.log" 2>&1
sleep 20; echo "host_used_no_vm,$(host_used)" | tee "$out/mem-host-baseline.csv"
kc start -p "$p" >>"$raw/restart.log" 2>&1 || { echo "start failed, see $raw/restart.log" >&2; exit 1; }
t0=$(date +%s)
echo "$hdr" >"$out/mem.csv"
sleep 30; snap mem.csv boot
ctx=colima-$p
docker --context "$ctx" build -q -t vmm-bench - >/dev/null <<'EOF'
FROM alpine:3.22
RUN apk add --no-cache fio ripgrep coreutils findutils tar
EOF
kssh sh -c "sudo sh -c 'echo 3 > /proc/sys/vm/drop_caches'; $lab/tools/lat-linux-arm64 $lab/lat 20000" >"$raw/lat.txt" 2>&1
"$here/bench-fs.sh" "$ctx" r16 | tee "$raw/bench-fs.csv"
# GNU tar skips reading file data when the archive is /dev/null.
docker --context "$ctx" run --rm -v "$lab/corpus/cms:/src:ro" vmm-bench sh -c 'tar cf - -C /src . | wc -c' | tee "$raw/tar-bytes.txt"
snap mem.csv after_read
i0=$(date +%s)
echo "# read set done $((i0 - t0)) s after boot" | tee "$raw/timeline.txt"
for n in $(seq 1 30); do
  sleep $((i0 + n * 30 - $(date +%s)))
  snap mem.csv "idle_$((n * 30))s"
done
kssh bash -c "'systemctl list-timers krun-mem-trim.timer --no-pager; journalctl -b -u krun-mem-trim -o short-iso --no-pager; cat /proc/buddyinfo; grep -E \"^(compact_|pgfree|nr_free_pages)\" /proc/vmstat; cat /sys/module/page_reporting/parameters/page_reporting_order'" >"$raw/guest-end.txt" 2>&1
