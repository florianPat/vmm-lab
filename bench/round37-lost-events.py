#!/usr/bin/env python3
"""Usage: round37-lost-events.py [rounds] [fast value ...]
Does the guest see the host's files as they are after FSEvents dropped events? While a storm of file events overruns
FSEvents and readers in the guest keep every cache warm, the host changes files the guest knows in ways that are hard to
notice (same size, restored mtime, directory with restored mtime, rename, delete, chmod). Then both sides list the tree."""
import json, os, random, shutil, subprocess, sys, threading, time

COUNTER = '/tmp/round37-fsevents'
HOME = os.path.expanduser('~'); W = HOME + '/.round37-lost'; T = W + '/tree'
WALK = r'''
import hashlib, json, os, sys
def walk(t):
    out = {}
    for d, ds, fs in os.walk(t):
        out[d[len(t):] + '/'] = [sorted(ds), sorted(fs), os.stat(d).st_mtime_ns]
        for f in fs:
            p = d + '/' + f
            try:
                s = os.lstat(p); b = open(p, 'rb').read()
                out[p[len(t):]] = [s.st_size, s.st_mode & 0o777, s.st_mtime_ns, hashlib.md5(b).hexdigest()]
            except OSError as e: out[p[len(t):]] = str(e.errno)
    return out
'''
exec(WALK)
subprocess.run(['cc', '-O2', os.path.dirname(os.path.abspath(__file__)) + '/round37-fsevents.c', '-framework', 'CoreServices', '-o', COUNTER], check=True)
def guest(code, *a, **k):
    return subprocess.Popen(['docker', '--context', 'colima-ktest', 'run', '--rm', '-i', '--privileged', '--pid=host', 'alpine:3',
        'nsenter', '-t', '1', '-m', '-u', '-n', '-i', 'python3', '-c', code, *a], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, text=True, **k)
def storm(stop):
    n = 0
    while not stop.is_set():
        d = f'{W}/storm{threading.get_ident()}-{n}'; n += 1; os.mkdir(d)
        for i in range(400): open(f'{d}/{i}', 'w').close()
        shutil.rmtree(d)
def mutate(rng, r):
    for d in sorted(os.listdir(T)):
        dd = f'{T}/{d}'; fs = sorted(os.listdir(dd)); st = os.stat(dd)
        for f in rng.sample(fs, 6):
            p = f'{dd}/{f}'; s = os.stat(p); k = rng.randrange(7)
            body = (f'{r}-{rng.random():.12f}' * 40)[:s.st_size]
            if k == 0: open(p, 'r+').write(body)                                              # same size
            if k == 1: open(p, 'r+').write(body); os.utime(p, ns=(s.st_atime_ns, s.st_mtime_ns)) # same size and mtime
            if k == 2: open(p, 'a').write('more')
            if k == 3: open(p + '.tmp', 'w').write(body); os.rename(p + '.tmp', p)
            if k == 4: os.rename(p, f'{dd}/r{r}-{rng.randrange(10**9)}')
            if k == 5: os.unlink(p); open(f'{dd}/n{r}-{rng.randrange(10**9)}', 'w').write(body)
            if k == 6: os.chmod(p, rng.choice([0o600, 0o644, 0o755]))
        if rng.random() < .5: os.utime(dd, ns=(st.st_atime_ns, st.st_mtime_ns))               # listing changed, mtime not
        time.sleep(.01)
rounds = int(sys.argv[1]) if len(sys.argv) > 1 else 5
for fast in sys.argv[2:] or ['223']:
    guest(f"open('/sys/module/virtiofs/parameters/fast','w').write('{fast}')").wait()
    shutil.rmtree(W, ignore_errors=True)
    for d in range(120):
        os.makedirs(f'{T}/d{d}')
        for f in range(25): open(f'{T}/d{d}/f{f}', 'w').write((f'{d}.{f} ' * 200)[:900])
    readers = [guest(WALK + 'import time\nt=time.time()\nwhile time.time()-t<float(sys.argv[2]): walk(sys.argv[1])', T, str(9 * rounds + 5)) for _ in range(2)]
    held = guest('import os,sys,time,json\nfs=[open(d+"/"+f,"rb") for d,_,x in os.walk(sys.argv[1]) for f in x[:2]]\ntime.sleep(3600)', T)
    rng = random.Random(1); bad = 0
    for r in range(rounds):
        stop = threading.Event(); w = subprocess.Popen([COUNTER, HOME, '5', '0', '0.02'], stdout=subprocess.PIPE, text=True)
        ts = [threading.Thread(target=storm, args=(stop,)) for _ in range(3)]; [t.start() for t in ts]
        time.sleep(1); mutate(rng, r); stop.set(); [t.join() for t in ts]
        time.sleep(1)
        g = json.loads(guest(WALK + 'print(json.dumps(walk(sys.argv[1])))', T).communicate()[0]); h = json.loads(json.dumps(walk(T)))
        diff = [k for k in set(g) | set(h) if g.get(k) != h.get(k)]; bad += len(diff)
        drops = w.communicate()[0].strip().splitlines()[-1].split('scan ')[1].split()[0]
        print(f'fast={fast} round {r}: {len(h)} entries, dropped events {drops}, different {len(diff)}', [(k, g.get(k), h.get(k)) for k in diff[:2]] if diff else '', flush=True)
    [p.kill() for p in readers]; held.kill()
    subprocess.run('docker --context colima-ktest ps -q --filter ancestor=alpine:3 | xargs docker --context colima-ktest rm -f', shell=True, capture_output=True)
    print(f'fast={fast}: {"OK" if not bad else "FAIL"}')
shutil.rmtree(W, ignore_errors=True)
