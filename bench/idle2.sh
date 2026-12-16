#!/usr/bin/env bash
# Usage: idle2.sh krun|vmm|vz <label> <seconds> [busy-dir]
# Host CPU per process and per thread (krunkit, or the com.docker.* processes) and guest CPU per process over a
# window, as % of one core. With busy-dir, a host process churns files there (FSEvents load).
# CSV lines: label,scope,name,percent_of_one_core
set -euo pipefail
lab=$(cd "$(dirname "$0")/.." && pwd)
export PATH=$lab/bin:$PATH
engine=$1 label=$2 secs=$3 busy=${4:-}
if [[ $engine == krun ]]; then
  pids=$(pgrep -f 'bin/krunkit .*colima-krun' | head -1)
  guest() { colima ssh -p krun -- sh -c 'cat /proc/stat | head -1; cat /proc/[0-9]*/stat 2>/dev/null; true'; }
elif [[ $engine == vz ]]; then # Homebrew Colima profile vz in $VZ_COLIMA_HOME (round18-lib.sh)
  pids=$(pgrep -f "com.apple.Virtualization.VirtualMachine|$VZ_COLIMA_HOME" | tr '\n' ' ')
  guest() { COLIMA_HOME=$VZ_COLIMA_HOME /opt/homebrew/bin/colima ssh -p vz -- sh -c 'cat /proc/stat | head -1; cat /proc/[0-9]*/stat 2>/dev/null; true'; }
else
  pids=$(pgrep -f '/Applications/Docker.app/Contents/' | tr '\n' ' ')
  guest() { docker --context desktop-linux run --rm --privileged --pid=host alpine sh -c 'cat /proc/stat | head -1; cat /proc/[0-9]*/stat 2>/dev/null; true'; }
fi
snap() { ps -M -p ${pids// /,} 2>/dev/null | awk 'NR>1'; }
tmp=$(mktemp -d)
snap >"$tmp/h0"; guest >"$tmp/g0"; t0=$(date +%s)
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
snap >"$tmp/h1"; guest >"$tmp/g1"; t1=$(date +%s)
python3 - "$label" "$tmp" "$((t1 - t0))" <<'PY'
import os, re, sys
label, tmp, dt = sys.argv[1], sys.argv[2], float(sys.argv[3])
def secs(s):
    p = [float(x) for x in re.split("[:]", s)]
    return p[0] * 60 + p[1] if len(p) == 2 else p[0] * 3600 + p[1] * 60 + p[2]
def host(f):
    procs, threads = {}, {}
    for line in open(os.path.join(tmp, f)):
        pid = re.search(r"\b(\d+)\b", line.split("??")[0] if "??" in line else line).group(1)
        st, ut = re.findall(r"\d+:\d+(?:\.\d+)?", line)[:2]
        t = secs(st) + secs(ut)
        rest = line.rsplit(ut, 1)[1].strip()
        if rest:
            procs[pid] = [os.path.basename(rest).split(" --")[0], 0.0]
        procs[pid][1] += t
        i = sum(1 for k in threads if k[0] == pid)
        threads[(pid, i)] = t
    return procs, threads
p0, t0 = host("h0"); p1, t1 = host("h1")
total = 0.0
for pid, (name, t) in p1.items():
    d = t - p0.get(pid, [name, t])[1]
    total += d
    if 100 * d / dt >= 0.05:
        print(f"{label},host_proc,{name}[{pid}],{100 * d / dt:.2f}")
print(f"{label},host_total,all,{100 * total / dt:.2f}")
top = sorted(((t1[k] - t0.get(k, t1[k]), k) for k in t1), reverse=True)[:6]
for d, (pid, i) in top:
    print(f"{label},host_thread,{p1[pid][0]}[{pid}]#{i},{100 * d / dt:.2f}")
def guest(f):
    lines = open(os.path.join(tmp, f)).read().splitlines()
    cpu = sum(int(x) for i, x in enumerate(lines[0].split()[1:]) if i in (0, 1, 2, 5, 6))
    procs = {}
    for l in lines[1:]:
        m = re.match(r"(\d+) \((.*)\) \S+ (.*)", l)
        if m:
            rest = m.group(3).split()
            procs[m.group(1)] = (m.group(2), int(rest[10]) + int(rest[11]))
    return cpu, procs
hz = 100
c0, g0 = guest("g0"); c1, g1 = guest("g1")
print(f"{label},guest_total,all,{100 * (c1 - c0) / hz / dt:.2f}")
deltas = sorted(((t - g0.get(p, (n, t))[1], n, p) for p, (n, t) in g1.items()), reverse=True)[:6]
for d, n, p in deltas:
    print(f"{label},guest_proc,{n}[{p}],{100 * d / hz / dt:.2f}")
PY
rm -rf "$tmp"
