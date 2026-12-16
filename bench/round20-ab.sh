#!/usr/bin/env bash
# Usage: round20-ab.sh <rounds> <timeout_ms>...  -- entry/attr timeout A/B on the bind mount, one fresh krun boot per
# value and round, values interleaved. Per boot: round20-write.sh bind, bench-fs.sh (find/grep warm/cold,
# php_like_stat_10k), pause_stat (php_like_stat_10k pass in one container right after a warm pass and again after
# 70 s idle, ms), round20-notify.sh (host change -> container visible, ms; round 1 also with the notify agent
# stopped). AB_STEPS (default "write fs pause notify") selects steps; READER goes to round20-notify.sh. Stops before a boot when the owner is active, on battery or past 09:00 (round20-lib.sh quiet_or_stop).
# CSV rows label,test,value -> results/round20/ab.csv, label = t<timeout_ms>.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
. "$here/round20-lib.sh"
rounds=$1; shift
corpus=$lab/corpus/cms
has() { [[ " ${AB_STEPS:-write fs pause notify} " == *" $1 "* ]]; }
for r in $(seq "$rounds"); do
  for ms in "$@"; do
    quiet_or_stop "ab r$r t$ms" || { krun_down; exit 3; }
    KRUN_FS_ATTR_TIMEOUT_MS=$ms KRUN_FS_ENTRY_TIMEOUT_MS=$ms krun_up "t$ms r$r" || exit 1
    l=t$ms
    has write && "$here/round20-write.sh" bind "$l" | tee -a "$r20/ab.csv"
    has fs && "$here/bench-fs.sh" colima-krun "$l" | grep -v find_warm_twice | tee -a "$r20/ab.csv"
    has pause && docker --context colima-krun run --rm -v "$corpus:/src:ro" vmm-bench sh -c '
      find /src/vendor -name "*.php" | head -10000 > /tmp/l
      p() { s=$(date +%s%N); xargs stat -c %s < /tmp/l >/dev/null; echo $(( ($(date +%s%N) - s) / 1000000 )); }
      p >/dev/null; echo "'"$l"',pause_stat_warm_ms,$(p)"; sleep 70; echo "'"$l"',pause_stat_after70s_ms,$(p)"' | tee -a "$r20/ab.csv"
    has notify && "$here/round20-notify.sh" "$l" $([[ $r == 1 ]] && echo agent) | tee -a "$r20/ab.csv"
  done
done
krun_down
