#!/usr/bin/env python3
"""Usage: round8-median.py <csv> [label-prefix...]  -- median (min-max) per label and test of label,test,value rows."""
import collections
import statistics
import sys

rows = collections.defaultdict(list)
order = []
for line in open(sys.argv[1]):
    parts = line.strip().split(",")
    if len(parts) != 3 or line.startswith("#"):
        continue
    label, test, value = parts
    if len(sys.argv) > 2 and not any(label.startswith(p) for p in sys.argv[2:]):
        continue
    try:
        rows[(label, test)].append(float(value))
    except ValueError:
        continue
    if (label, test) not in order:
        order.append((label, test))
for key in order:
    v = rows[key]
    print(f"{key[0]},{key[1]},{statistics.median(v):g},{min(v):g},{max(v):g},n={len(v)}")
