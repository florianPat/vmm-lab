#!/usr/bin/env python3
"""Usage: round37-listing-race.py <seconds> <files>
The Mac appends to and removes files of a big directory while the guest lists it with cold names; both must agree afterwards."""
import os,sys,time,random,subprocess,shutil
W=os.path.expanduser('~/.k14s'); shutil.rmtree(W,ignore_errors=True); os.makedirs(W); N=int(sys.argv[2])
for i in range(N): open(f'{W}/file-with-a-name-{i:05d}','w').close()
code=r'''
import os,sys
W=sys.argv[1]
print('ready',flush=True)
for l in sys.stdin:
    if l[0]=='l':
        open('/proc/sys/vm/drop_caches','w').write('2'); print('go',flush=True)
        fd=os.open(W,os.O_RDONLY|os.O_DIRECTORY); it=os.scandir(fd); n=[next(it).name for _ in range(100)]; print('listed',flush=True)
        it.close(); os.close(fd)
    else:
        r=[]
        for x in n:
            try: r.append(x+' '+str(os.stat(W+'/'+x).st_size))
            except OSError as e: r.append(x+' E%d'%e.errno)
        print('|'.join(r),flush=True)
'''
p=subprocess.Popen(['docker','--context','colima-ktest','run','--rm','-i','--privileged','--pid=host','alpine:3','nsenter','-t','1','-m','-u','-n','-i','python3','-c',code,W],stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True)
rd=lambda:p.stdout.readline().strip(); wr=lambda s:(p.stdin.write(s+'\n'),p.stdin.flush())
assert rd()=='ready'; time.sleep(1); wr('l'); rd(); rd(); wr('s'); first=[x.split(' ')[0] for x in rd().split('|')]
end=time.time()+float(sys.argv[1]); rounds=stale=ghost=0; ms=[]
while time.time()<end:
    wr('l'); rd(); t=time.time(); time.sleep(random.random()*.025)
    f=random.sample(first,20)
    for x in f[:18]: open(f'{W}/{x}','a').write('x')
    for x in f[18:]: os.unlink(f'{W}/{x}')
    rd(); ms.append(time.time()-t); time.sleep(.3); wr('s')
    for r in rd().split('|'):
        x,s=r.split(' ')
        try: h=str(os.stat(f'{W}/{x}').st_size)
        except FileNotFoundError: h='E2'
        if s!=h:
            if h=='E2': ghost+=1
            else: stale+=1
    for x in f[18:]: open(f'{W}/{x}','w').close()
    rounds+=1; time.sleep(.05)
p.stdin.close(); p.wait(); ms.sort(); print(f'rounds {rounds} stale sizes {stale} ghosts {ghost} listing median {ms[len(ms)//2]*1000:.0f} ms'); shutil.rmtree(W)
