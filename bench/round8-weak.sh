#!/usr/bin/env bash
# Usage: round8-weak.sh  -- round 7 item 10: find_cold on the corpus with krun at 4 vCPU / 4 GiB unpinned (recommended
# config, each run after a fresh VM start and dropped caches), then the same at 11 / 8. colima.yaml/lima.yaml are
# restored from results/round8/backup and byte-compared on any exit. CSV rows to results/round8/weak.csv.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
. "$here/round8-lib.sh"
b=$r8/backup corpus=$lab/corpus/cms
restore() {
  colima stop krun >/dev/null 2>&1
  cp -p "$b/krun-colima.yaml" ~/.colima/krun/colima.yaml
  cp -p "$b/lima-colima.yaml" ~/.colima/_lima/colima-krun/colima.yaml
  cp -p "$b/lima.yaml" ~/.colima/_lima/colima-krun/lima.yaml
  for f in krun-colima.yaml:$HOME/.colima/krun/colima.yaml lima-colima.yaml:$HOME/.colima/_lima/colima-krun/colima.yaml lima.yaml:$HOME/.colima/_lima/colima-krun/lima.yaml; do
    cmp "$b/${f%%:*}" "${f#*:}" && echo "# ${f#*:} identical to backup"
  done
}
find_cold() { # label
  local i s e
  for i in 1 2 3; do
    power_gate "weak $1 $i"
    krun_rec
    echo "# $1 guest: nproc $(colima ssh -p krun -- nproc), MemTotal $(colima ssh -p krun -- awk '/MemTotal/{print $2}' /proc/meminfo) kB" >&2
    docker --context colima-krun run --rm --privileged --pid=host vmm-bench sh -c 'sync; echo 3 > /proc/sys/vm/drop_caches'
    s=$(python3 -c 'import time; print(time.monotonic())')
    docker --context colima-krun run --rm -v "$corpus:/src:ro" vmm-bench sh -c 'find /src -type f -printf "%s\n" | wc -l' >/dev/null
    e=$(python3 -c 'import time; print(time.monotonic())')
    echo "$1,find_cold,$(python3 -c "print('%.2f' % ($e - $s))")" | tee -a "$r8/weak.csv"
  done
}
trap restore EXIT
colima stop krun >/dev/null 2>&1
sed -i '' -e 's/^cpu: 11$/cpu: 4/' -e 's/^memory: 8$/memory: 4/' ~/.colima/krun/colima.yaml
grep -E '^(cpu|memory):' ~/.colima/krun/colima.yaml >&2
find_cold r8-krun-4cpu-4g
restore
find_cold r8-krun-11cpu-8g
