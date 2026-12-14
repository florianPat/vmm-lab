#!/usr/bin/env bash
# Usage: weakmac-all.sh  -- the weak-Mac blocks after the three pinned Docker VMM runs: VMM idle, contention and
# an unpinned run; no-VM baseline; krun full and krun without polling at 4 vCPU / 4 GiB (3 pinned runs, idle,
# contention, 1 unpinned run each). weakmac-restore.sh runs on any exit.
set -uo pipefail
. "$(dirname "$0")/app.sh"
here=$(cd "$(dirname "$0")" && pwd)
. "$here/weakmac-lib.sh"
idle=${IDLE_SECS:-720}
trap '"$here/weakmac-restore.sh" >"$wres/restore.log" 2>&1' EXIT
step() { echo "== $(date +%T) $*"; "$@" || { echo "failed ($?): $*"; exit 1; }; }
step "$here/weakmac-idle.sh" vmm wm-idle-vmm "$idle"
step "$here/weakmac-contention.sh" vmm wm-cont-vmm
WEAK_PIN=0 step "$here/weakmac-bench.sh" vmm wm-unpinned-vmm-1
docker --context desktop-linux stop $(docker --context desktop-linux ps -q --filter name="$APP") >/dev/null
docker desktop stop >/dev/null 2>&1
for _ in $(seq 60); do pgrep -f 'Docker Sailor.app' >/dev/null || break; sleep 1; done
cp -p "$wres/backup/settings-store.json" "$HOME/Library/Group Containers/group.com.docker/settings-store.json"
echo "novm,host_mem,$(host_mem)" >>"$wres/memory.csv"
step "$here/weakmac-contention.sh" none wm-cont-novm
sed -i '' -e 's/^cpu: 11$/cpu: 4/' -e 's/^memory: 8$/memory: 4/' ~/.colima/krun/colima.yaml
grep -E '^(cpu|memory):' ~/.colima/krun/colima.yaml
for m in full nopoll; do
  for i in 1 2 3; do step "$here/weakmac-bench.sh" krun-$m wm-krun-$m-$i; done
  echo "# guest: nproc $(colima ssh -p krun -- nproc), MemTotal $(colima ssh -p krun -- awk '/MemTotal/{print $2}' /proc/meminfo) kB"
  step "$here/weakmac-idle.sh" krun wm-idle-krun-$m "$idle"
  step "$here/weakmac-contention.sh" krun-$m wm-cont-krun-$m
  WEAK_PIN=0 step "$here/weakmac-bench.sh" krun-$m wm-unpinned-krun-$m-1
done
echo "== $(date +%T) done"
