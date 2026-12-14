#!/usr/bin/env bash
# Usage: round7-weak.sh  -- item 10: krun at 4 vCPU / 4 GiB unpinned with the recommended config, three runs of
# micro, bench-fs, after-pause requests and lat; then colima.yaml/lima.yaml restored from results/round7/backup
# (byte-compared) and krun restarted once at 11 / 8 to check. Restore runs on any exit.
set -uo pipefail
. "$(dirname "$0")/app.sh"
here=$(cd "$(dirname "$0")" && pwd)
. "$here/round7-lib.sh"
res=$lab/results b=$r7/backup
restore() {
  colima stop krun >/dev/null 2>&1
  cp -p "$b/krun-colima.yaml" ~/.colima/krun/colima.yaml
  cp -p "$b/lima-colima.yaml" ~/.colima/_lima/colima-krun/colima.yaml
  cp -p "$b/lima.yaml" ~/.colima/_lima/colima-krun/lima.yaml
  krun_rec
  echo "# restored: nproc $(colima ssh -p krun -- nproc), MemTotal $(colima ssh -p krun -- awk '/MemTotal/{print $2}' /proc/meminfo) kB"
  for f in krun-colima.yaml:$HOME/.colima/krun/colima.yaml lima-colima.yaml:$HOME/.colima/_lima/colima-krun/colima.yaml lima.yaml:$HOME/.colima/_lima/colima-krun/lima.yaml; do
    cmp "$b/${f%%:*}" "${f#*:}" && echo "# ${f#*:} identical to backup"
  done
}
trap restore EXIT
colima stop krun >/dev/null 2>&1
sed -i '' -e 's/^cpu: 11$/cpu: 4/' -e 's/^memory: 8$/memory: 4/' ~/.colima/krun/colima.yaml
grep -E '^(cpu|memory):' ~/.colima/krun/colima.yaml
for i in 1 2 3; do
  power_gate "weak $i"
  krun_rec
  echo "# guest: nproc $(colima ssh -p krun -- nproc), MemTotal $(colima ssh -p krun -- awk '/MemTotal/{print $2}' /proc/meminfo) kB"
  d() { docker --context colima-krun "$@"; }
  d start $(d ps -aq --filter name="$APP") >/dev/null
  d restart "$APP-apache-1" >/dev/null
  sleep 5
  "$lab/bench/micro.sh" colima-krun "r7-weak-krun-$i" | tee -a "$r7/micro.csv"
  "$lab/bench/bench-fs.sh" colima-krun "r7-weak-krun-$i" | tee -a "$r7/knobs.csv"
  "$lab/bench/pause-bench.sh" colima-krun "r7-weak-krun-$i" | tee -a "$r7/pause.csv"
  "$lab/bench/lat.sh" "r7-weak-krun-$i" >/dev/null && mv "$res/lat-r7-weak-krun-$i.txt" "$r7/"
  grep -E 'getattr' "$r7/lat-r7-weak-krun-$i.txt"
done
