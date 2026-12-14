#!/usr/bin/env bash
# Usage: round12-mem.sh <label> [settle-seconds]  -- krunkit memory of the running krun VM through the steps of
# round 12: now (call right after a fresh boot), after reading 3 GiB of the data disk once (guest page cache),
# after drop_caches, after a container that allocates 2 GB exits. Rows to results/round12/mem.csv:
# label,step,krunkit_rss_mb,footprint_mb,guest_used_mb,guest_buffcache_mb,guest_free_mb
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
. "$here/round12-lib.sh"
label=$1 settle=${2:-30}
pid=$(krun_pid)
snap() {
  sleep "$settle"
  local rss fp g
  rss=$(($(ps -o rss= -p "$pid") / 1024))
  fp=$(footprint -p "$pid" 2>/dev/null | sed -n 's/.*Footprint: \([0-9.]*\) \([MG]B\).*/\1 \2/p' | awk '{print ($2 == "GB") ? $1 * 1024 : $1}')
  g=$(kssh free -m | awk '/^Mem:/ {print $3","$6","$4}')
  echo "$label,$1,$rss,$fp,$g" | tee -a "$r12/mem.csv"
}
snap boot
kssh sudo dd if=/dev/vdb of=/dev/null bs=1M count=3072 status=none
snap read3g
kssh sudo sh -c 'sync; echo 3 >/proc/sys/vm/drop_caches'
snap drop_caches
kdocker run --rm node:22-alpine node -e 'const b = Buffer.alloc(2e9, 1); console.log(b[12345])' >/dev/null
snap alloc2g_exit
