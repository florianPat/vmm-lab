#!/usr/bin/env bash
# Usage: profile-fs.sh <label> [find-cold-only]  -- with a KRUN_FS_PROFILE=1 lab build running: runs find cold/warm and grep
# twice on the corpus, 6 s apart, and prints the per-opcode server counts libkrun logged for each phase.
set -euo pipefail
lab=$(cd "$(dirname "$0")/.." && pwd)
export PATH=$lab/bin:$PATH
log=~/.colima/_lima/colima-krun/krunkit.log
d() { docker --context colima-krun "$@"; }
run() { d run --rm -v "$lab/corpus/cms:/src:ro" vmm-bench sh -c "$1" >/dev/null; }
phase() {
  local name=$1 cmd=$2 from s e
  sleep 6; from=$(wc -l <"$log")
  s=$(python3 -c 'import time; print(time.monotonic())'); run "$cmd"; e=$(python3 -c 'import time; print(time.monotonic())')
  sleep 6
  # libkrun prints its stats with the next request after 5 s: a lookup of a new name flushes this phase's.
  colima ssh -p krun -- ls "$lab/corpus/flush-$RANDOM$RANDOM" >/dev/null 2>&1 || true
  sleep 0.5
  echo "== $1 $(python3 -c "print('%.2f' % ($e - $s))") s"
  tail -n +"$((from + 1))" "$log" | grep 'lab fs profile' | sed 's/.*server\[//; s/\]$//' |
    python3 -c '
import sys, collections
n = collections.Counter(); t = collections.Counter()
for line in sys.stdin:
    for item in line.split():
        op, rest = item.split(":"); c, us = rest.rstrip("us").split("x")
        n[op] += int(c); t[op] += int(c) * float(us)
for op in sorted(n, key=lambda o: -t[o]):
    print(f"  {op:6} {n[op]:8d} x {t[op]/n[op]:6.1f} us = {t[op]/1e6:6.2f} s")'
}
drop() {
  d run --rm --privileged --pid=host vmm-bench sh -c 'sync; echo 3 > /proc/sys/vm/drop_caches'
  colima ssh -p krun -- ls "$lab/corpus/flush-$RANDOM$RANDOM" >/dev/null 2>&1 || true
}
if [[ ${2:-} == find-cold-only ]]; then
  for i in 1 2 3; do drop; phase "find_cold_$i" 'find /src -type f -printf "%s\n" | wc -l'; done
  exit
fi
drop
phase find_cold 'find /src -type f -printf "%s\n" | wc -l'
phase find_warm 'find /src -type f -printf "%s\n" | wc -l'
phase grep_1 'rg -c --no-ignore -t php namespace /src | wc -l'
phase grep_2 'rg -c --no-ignore -t php namespace /src | wc -l'
phase grep_2_j1 'rg -j1 -c --no-ignore -t php namespace /src | wc -l'
