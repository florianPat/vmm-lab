#!/usr/bin/env python3
"""Usage: round14-summary.py  -- medians (min, max) per engine of the round 14 CSVs into results/round14/summary.csv:
block,test,krun_median,krun_min,krun_max,vmm_median,vmm_min,vmm_max,n_krun,n_vmm. Labels are <engine>-<mode>[-run]."""
import csv, collections, os, re, statistics
r14 = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'results', 'round14')
blocks = {'micro': 'p', 'read': 'p', 'write': 'p', 'db': 'p', 'lando': 'lando', 'ecore': 'ecore'}
d = collections.defaultdict(list)
for f, block in blocks.items():
    for r in csv.reader(open(os.path.join(r14, f + '.csv'))):
        if len(r) < 3 or not re.match(r'(krun|vmm)-', r[0]):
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
    w.writerow(['block', 'test', 'krun_median', 'krun_min', 'krun_max', 'vmm_median', 'vmm_min', 'vmm_max', 'n_krun', 'n_vmm'])
    for name, test in dict.fromkeys((k[0], k[1]) for k in d):
        row = [name, test]
        for e in ('krun', 'vmm'):
            v = d.get((name, test, e), [])
            row += ['%g' % statistics.median(v), '%g' % min(v), '%g' % max(v)] if v else ['', '', '']
        row += [len(d.get((name, test, 'krun'), [])), len(d.get((name, test, 'vmm'), []))]
        w.writerow(row)
