#!/usr/bin/env python3
"""Medians per engine/label/test from the round 14b CSVs -> results/round14b/summary.csv (engine,label,test,median,n)."""
import csv, os, statistics, sys
from collections import defaultdict

d = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "results", "round14b")
rows = defaultdict(list)


def num(s):
    try:
        return float(s.split()[0])
    except (ValueError, IndexError):
        return None


for name, shape in [("net", "elt_rv"), ("wake", "elt_rv"), ("dax", "elt_rv"), ("sock", "eltv"),
                    ("micro", "ltv"), ("read", "ltv"), ("http", "http")]:
    p = os.path.join(d, name + ".csv")
    if not os.path.exists(p):
        continue
    for r in csv.reader(open(p)):
        if not r or r[0].startswith("#") or r[0] == "engine":
            continue
        if shape == "elt_rv" and len(r) >= 5:
            k, v = (r[0], r[1], r[2]), num(r[4])
        elif shape == "eltv" and len(r) >= 4:
            k, v = (r[0], r[1], r[2]), num(r[3])
        elif shape == "ltv" and len(r) >= 3:
            k, v = ("krun", r[0], name + ":" + r[1]), num(r[2])
        elif shape == "http" and len(r) >= 4:
            k, v = ("vmm" if "vmm" in r[0] else "krun", r[0], "http:" + r[1] + ":" + r[2]), num(r[3])
        else:
            continue
        if v is not None:
            rows[k].append(v)

out = csv.writer(open(os.path.join(d, "summary.csv"), "w", newline=""))
out.writerow(["engine", "label", "test", "median", "n"])
for k in sorted(rows):
    out.writerow([*k, "%.4g" % statistics.median(rows[k]), len(rows[k])])
if "-q" not in sys.argv:
    print(open(os.path.join(d, "summary.csv")).read())
