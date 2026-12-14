#!/usr/bin/env bash
# Usage: round10-modcheck.sh <label>  module state, correctness.sh, host edit visibility (probe.py),
# guest interrupts and latency during one lat run, kernel log; output in results/round10/modcheck-<label>.txt
set -uo pipefail
. "$(dirname "$0")/round10-lib.sh"
label=$1
out=$r10/modcheck-$label.txt
g() { colima ssh -p krun -- sh -c "$1"; }
{
  power_gate "modcheck $label"
  echo "== module"
  g 'modinfo -n virtiofs; cat /sys/module/virtiofs/srcversion; ls /sys/module/virtiofs/parameters/ 2>&1 | tr "\n" " "; echo; cat /sys/module/virtiofs/parameters/poll_us 2>&1; systemctl is-active krun-notify-agent; journalctl -u krun-notify-agent -b --no-pager | tail -2'
  grep -h 'lab virtio-fs knobs' ~/.colima/_lima/colima-krun/krunkit.log | tail -1
  echo "== correctness.sh"
  "$lab/bench/correctness.sh"
  echo "== probe.py (60 s)"
  mkdir -p "$lab/inotify-test/r10-probe"
  python3 "$lab/tools/probe.py" colima-krun "$lab/inotify-test/r10-probe" 60 "$label"
  docker --context colima-krun rm -f r6-probe >/dev/null 2>&1
  echo "== interrupts during lat.sh"
  before=$(g 'grep -i virtio /proc/interrupts' | awk '{s=0; for(i=2;i<=12;i++) s+=$i; print $NF, s}')
  s=$(python3 -c 'import time; print(time.monotonic())')
  "$lab/bench/lat.sh" "r10-$label" 20000 | grep -E 'getattr|open_close|lookup'
  e=$(python3 -c 'import time; print(time.monotonic())')
  after=$(g 'grep -i virtio /proc/interrupts' | awk '{s=0; for(i=2;i<=12;i++) s+=$i; print $NF, s}')
  join <(echo "$before" | sort) <(echo "$after" | sort) | awk -v t="$(python3 -c "print($e-$s)")" '$3>$2 {printf "%s %d irqs, %.0f/s\n", $1, $3-$2, ($3-$2)/t}'
  echo "== kernel log"
  g 'sudo dmesg | grep -i -E "virtio|fuse|virtiofs|hung|stall|unknown parameter|BUG|WARN" | tail -15'
} 2>&1 | tee "$out"
