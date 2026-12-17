#!/usr/bin/env python3
"""Usage: round23-summary.py  -- medians (min, max, n) of the valid E-core runs per engine/mode/test from
results/round23/write.csv into results/round23/summary.csv."""
import csv, statistics, pathlib, collections

d = pathlib.Path(__file__).resolve().parent.parent / "results" / "round23"
runs = collections.defaultdict(list)
for label, test, sec, mode, valid, *_ in csv.reader(open(d / "write.csv")):
    if valid == "1":
        runs[(label.split("-")[0], mode, test)].append(float(sec))
with open(d / "summary.csv", "w", newline="") as f:
    w = csv.writer(f)
    w.writerow(["engine", "mode", "test", "median_s", "min_s", "max_s", "n"])
    for (e, m, t), v in sorted(runs.items()):
        w.writerow([e, m, t, "%.2f" % statistics.median(v), "%.2f" % min(v), "%.2f" % max(v), len(v)])
print(open(d / "summary.csv").read())
