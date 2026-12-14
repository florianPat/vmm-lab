#!/usr/bin/env bash
# Usage: idle-cpu.sh <label> <seconds> [busy-dir]
# CPU used by krunkit (host), the whole guest and the guest notify agent over a window, as % of one core.
# With busy-dir, a host process creates, rewrites and deletes files there during the window (FSEvents load).
# CSV: label,metric,percent_of_one_core
set -euo pipefail
lab=$(cd "$(dirname "$0")/.." && pwd)
export PATH=$lab/bin:$PATH
label=$1 secs=$2 busy=${3:-}
pid=$(pgrep -f 'bin/krunkit .*colima-krun' | head -1)
host_cpu() { ps -o time= -p "$pid" | awk -F'[:.]' '{ if (NF==4) print $1*3600+$2*60+$3+$4/100; else print $1*60+$2+$3/100 }'; }
guest() {
  colima ssh -p krun -- sh -c 'a=$(systemctl show -p MainPID --value krun-notify-agent); \
    awk "/^cpu /{print \$2+\$3+\$4+\$7+\$8}" /proc/stat; awk "{print \$14+\$15}" /proc/$a/stat; getconf CLK_TCK'
}
h0=$(host_cpu); g0=($(guest)); t0=$(date +%s)
if [[ -n $busy ]]; then
  mkdir -p "$busy"
  python3 - "$busy" "$secs" <<'PY' &
import os, sys, time
d, end = sys.argv[1], time.monotonic() + float(sys.argv[2])
n = 0
while time.monotonic() < end:
    p = os.path.join(d, f"f{n % 2000}")
    with open(p, "w") as f:
        f.write("x" * (n % 4096))
    if n % 3 == 0:
        os.unlink(p)
    n += 1
print(f"busy writer: {n} ops", file=sys.stderr)
PY
  wpid=$!
fi
sleep "$secs"
[[ -n $busy ]] && wait "$wpid" && rm -rf "$busy"
h1=$(host_cpu); g1=($(guest)); t1=$(date +%s)
python3 - "$label" "$h0" "$h1" "${g0[0]}" "${g1[0]}" "${g0[1]}" "${g1[1]}" "${g1[2]}" "$((t1 - t0))" <<'PY'
import sys
label, h0, h1, g0, g1, a0, a1, hz, dt = sys.argv[1], *map(float, sys.argv[2:])
print(f"{label},krunkit_host,{100 * (h1 - h0) / dt:.1f}")
print(f"{label},guest_total,{100 * (g1 - g0) / hz / dt:.1f}")
print(f"{label},guest_notify_agent,{100 * (a1 - a0) / hz / dt:.2f}")
PY
