# Usage: round30-summary.py <csv>   medians per side and the ratio to native
import collections, csv, statistics, sys

runs = collections.defaultdict(lambda: collections.defaultdict(list))
for r in csv.DictReader(open(sys.argv[1])):
    runs[r["test"]][r["side"]].append(float(r["seconds"]))
for test, sides in runs.items():
    base = statistics.median(sides["native"])
    print(f"{test:22}", "  ".join(f"{s} {statistics.median(v):.3f} [{min(v):.3f}-{max(v):.3f}] x{statistics.median(v) / base:.2f}" for s, v in sides.items()))
