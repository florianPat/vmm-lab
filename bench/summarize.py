#!/usr/bin/env python3
"""Usage: summarize.py <label-prefix>...  -- median and spread (min-max) per test over the repetitions
<prefix>-1, <prefix>-2, ... in micro.csv, knobs.csv, pause.csv, parallel.csv and lat-<label>.txt (p50)."""
import csv, glob, os, re, statistics, sys
res = os.path.join(os.path.dirname(__file__), "..", "results")
rows = {}
for name in ("micro.csv", "knobs.csv", "pause.csv", "parallel.csv"):
    with open(os.path.join(res, name)) as f:
        for r in csv.reader(f):
            if len(r) >= 3:
                rows.setdefault(r[0], {})[r[1]] = r[2]
for path in glob.glob(os.path.join(res, "lat-*.txt")):
    label = os.path.basename(path)[4:-4]
    for line in open(path):
        m = re.match(r"(\w+)\s+n=\s*\d+\s+mean=\s*[\d.]+\s+p50=\s*([\d.]+)", line)
        if m:
            rows.setdefault(label, {})["lat_p50_us_" + m.group(1)] = m.group(2)
for prefix in sys.argv[1:]:
    reps = [l for l in rows if re.fullmatch(re.escape(prefix) + r"-\d+", l)]
    tests = sorted({t for l in reps for t in rows[l]})
    for t in tests:
        vals = []
        for l in reps:
            try:
                vals.append(float(rows[l][t]))
            except (KeyError, ValueError):
                pass
        if vals:
            print(f"{prefix},{t},{statistics.median(vals):g},{min(vals):g},{max(vals):g},{len(vals)}")
