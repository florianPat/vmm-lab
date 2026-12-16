#!/usr/bin/env python3
"""Usage: round18-summary.py  -- medians (min, max) per engine of the round 18 CSVs into results/round18/summary.csv:
block,test,<engine>_median,_min,_max for krun, vmm, vz, then n per engine. Labels are <engine>-<mode>[-run]."""
import csv, collections, os, re, statistics
r14 = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'results', 'round18')
blocks = {'micro': 'p', 'read': 'p', 'write': 'p', 'db': 'p', 'lando': 'lando', 'ecore': 'ecore'}
d = collections.defaultdict(list)
for f, block in blocks.items():
    path = os.path.join(r14, f + '.csv')
    for r in csv.reader(open(path)) if os.path.exists(path) else []:
        if len(r) < 3 or not re.match(r'(krun|vmm|vz)-', r[0]):
            continue
        eng, rest = r[0].split('-', 1)
        mode = 'load' if rest.endswith('load') else re.sub(r'-\d+$', '', rest)
        name = f if block != 'ecore' else 'ecore-' + mode
        try:
            d[(name, r[1], eng)].append(float(r[2]))
        except ValueError:
            pass
with open(os.path.join(r14, 'summary.csv'), 'w', newline='') as o:
    w = csv.writer(o)
    engines = ('krun', 'vmm', 'vz')
    w.writerow(['block', 'test'] + [e + s for e in engines for s in ('_median', '_min', '_max')] + ['n_' + e for e in engines])
    for name, test in dict.fromkeys((k[0], k[1]) for k in d):
        row = [name, test]
        for e in engines:
            v = d.get((name, test, e), [])
            row += ['%g' % statistics.median(v), '%g' % min(v), '%g' % max(v)] if v else ['', '', '']
        row += [len(d.get((name, test, e), [])) for e in engines]
        w.writerow(row)
