#!/usr/bin/env python3
"""Phases of the last krun start: python3 round15-phases.py <instance dir> <colima log with epoch prefixes>.
Prints ram_mapped, ssh_port (usernet forwarder ready), running (all requirements met) and colima_done, in
seconds after the first colima line."""
import json, re, sys
from datetime import datetime

inst, clog = sys.argv[1], sys.argv[2]
t0 = float(open(clog).readline().split()[0])
done = [float(l.split()[0]) for l in open(clog) if 'msg=done' in l]
ram = [l for l in open(f"{inst}/krunkit.log") if 'guest RAM: mapped' in l][-1]
ram = datetime.fromisoformat(re.search(r'\[(\S+?)Z', ram).group(1) + '+00:00').timestamp()
ssh = running = None
for l in open(f"{inst}/ha.stdout.log"):
    try:
        e = json.loads(l)
    except ValueError:
        continue
    t = datetime.fromisoformat(e['time']).timestamp()
    if t < t0:
        continue
    st = e.get('status', {})
    if ssh is None and 'sshLocalPort' in st:
        ssh = t
    if running is None and st.get('running'):
        running = t
print(','.join('%.2f' % (x - t0) if x else '' for x in (ram, ssh, running, done[-1] if done else None)))
