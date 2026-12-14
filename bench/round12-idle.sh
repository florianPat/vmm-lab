#!/usr/bin/env bash
# Usage: round12-idle.sh <label> [windows] [seconds]  -- idle CPU of the running krun VM: n windows (default 3 x 60 s)
# of idle2.sh (host per thread, guest per process), plus krunkit idle wakeups (top) and guest interrupt and
# softirq deltas over the whole run. No load. Rows go to results/round12/idle.csv, details to idle-<label>.txt.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
. "$here/round12-lib.sh"
label=$1 n=${2:-3} secs=${3:-60}
pid=$(krun_pid)
txt=$r12/idle-$label.txt
gsnap() { kssh sh -c 'cat /proc/interrupts; echo ==; cat /proc/softirqs'; }
{
  echo "# $(date '+%F %T') $label: $(power_state); docker ps: $(kdocker ps --format '{{.Names}}' | tr '\n' ' ')"
  gsnap >"$r12/.g0"
  for i in $(seq 1 "$n"); do
    python3 "$lab/tools/threadcpu.py" "$pid" >"$r12/.t0"
    top -l 2 -s "$secs" -pid "$pid" -stats pid,cpu,idlew,power | tail -1 | sed "s/^/top window $i: /" &
    "$here/idle2.sh" krun "$label-$i" "$secs" | tee -a "$r12/idle.csv"
    wait
    python3 "$lab/tools/threadcpu.py" "$pid" >"$r12/.t1"
    python3 "$lab/tools/threadcpu.py" diff "$r12/.t0" "$r12/.t1" "$secs" "$label-$i" | tee -a "$r12/idle.csv"
  done
  gsnap >"$r12/.g1"
  echo "# guest interrupt deltas over the run (per CPU summed, top 15)"
  python3 - "$r12/.g0" "$r12/.g1" <<'PY'
import sys
def parse(f):
    irq, soft, part = {}, {}, 0
    for l in open(f):
        if l.startswith("=="):
            part = 1; continue
        p = l.split()
        if not p or not p[0].endswith(":"):
            continue
        nums = [int(x) for x in p[1:] if x.isdigit()]
        name = p[0] + " " + " ".join(x for x in p[1:] if not x.isdigit())[-40:]
        (soft if part else irq)[name] = sum(nums)
    return irq, soft
a, b = parse(sys.argv[1]), parse(sys.argv[2])
for title, x, y in (("irq", a[0], b[0]), ("softirq", a[1], b[1])):
    for k, v in sorted(((k, y[k] - x.get(k, 0)) for k in y), key=lambda t: -t[1])[:15]:
        if v:
            print(f"{title} {v:>8} {k}")
PY
} 2>&1 | tee -a "$txt"
rm -f "$r12"/.g? "$r12"/.t?
