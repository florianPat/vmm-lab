#!/usr/bin/env bash
# Round 5: every configuration three times on AC power, same lab libkrun (lab/round4) for all krun rows.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
lab=$here/..
export PATH=$lab/bin:$lab/lima/_output/bin:$PATH
g() { colima ssh -p krun -- sudo sh -c "$1"; }
poll() { g "echo 'options virtiofs poll_us=$1' > /etc/modprobe.d/virtiofs-poll.conf"; }
base=(KRUN_FS_ATTR_TIMEOUT_MS=1000 KRUN_FS_ENTRY_TIMEOUT_MS=60000 KRUN_FS_CACHE=always)
notify=(KRUN_FS_NOTIFY=1 KRUN_FS_ATTR_TIMEOUT_MS=60000 KRUN_FS_ENTRY_TIMEOUT_MS=60000 KRUN_FS_CACHE=always)
run() { local label=$1; shift; echo "== $label $(date +%T) $(pmset -g batt | head -1)"; env "$@" "$here/run-nolando.sh" "$label"; g 'uname -r; cat /sys/module/virtiofs/parameters/poll_us 2>/dev/null'; }
for i in 2 3; do echo "== r5-vmm-$i $(date +%T)"; "$here/vmm-run.sh" "r5-vmm-$i"; done
for i in 1 2 3; do run "r5-k70-p50-$i" "${base[@]}"; done
for i in 1 2 3; do run "r5-k70-p50-notify-$i" "${notify[@]}"; done
for q in 4 8; do for i in 1 2; do run "r5-k70-p50-notify-q$q-$i" "${notify[@]}" KRUN_FS_QUEUES=$q; done; done
poll 0
for i in 1 2 3; do run "r5-k70-p0-$i" "${base[@]}"; done
poll 50
"$here/guest-kernel.sh" 6.8.0-117-generic
for i in 1 2 3; do run "r5-k68-$i" "${base[@]}"; done
"$here/guest-kernel.sh" 7.0.0-44-generic
"$here/restart-krun.sh" lab >/dev/null 2>&1
g 'uname -r; cat /sys/module/virtiofs/parameters/poll_us'
colima stop krun
docker context use desktop-linux >/dev/null
echo "== done $(date +%T)"
