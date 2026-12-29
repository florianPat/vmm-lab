import subprocess,os,time,shutil,sys
W=os.path.expanduser('~/projects/vmm-lab/results/r33/coh'); D=['docker','--context','colima-ktest']
shutil.rmtree(W,ignore_errors=True); os.makedirs(W)
subprocess.run(D+['rm','-f','coh'],capture_output=True)
subprocess.run(D+['run','-d','--name','coh','--privileged','-v',W+':/w','-v','/sys/module/virtiofs/parameters:/par','-w','/w','node:'+sys.argv[1],'sleep','9999'],capture_output=True,check=True)
sh=subprocess.Popen(D+['exec','-i','coh','bash'],stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True)
def g(c):
    sh.stdin.write(c+'\necho "@@$?"\n'); sh.stdin.flush(); o=''
    while True:
        l=sh.stdout.readline()
        if '@@' in l: return o+l.split('@@')[0],int(l.split('@@')[1])
        o+=l
def seen(cond,t=3):
    s=time.time()
    while time.time()-s<t:
        if g(cond)[1]==0: return (time.time()-s)*1000
    return None
def fmt(x): 
    if None in x: return 'NEVER in %d of %d'%(x.count(None),len(x))
    return 'max %.0f ms, median %.0f ms'%(max(x),sorted(x)[len(x)//2])
for v in (0,15,31):
    g(f'echo {v} > /par/fast'); print('fast=%d'%v)
    a=[];b=[];c=[];e=[]
    for i in range(25):
        n=f'd{v}_{i}'; g(f'mkdir {n}; echo x>{n}/own; test -e {n}/h')
        open(f'{W}/{n}/h','w').write('1'); a.append(seen(f'test -e {n}/h'))
        os.mkdir(f'{W}/{n}/hd'); b.append(seen(f'test -d {n}/hd'))
        os.rename(f'{W}/{n}/own',f'{W}/{n}/moved'); c.append(seen(f'test -e {n}/moved -a ! -e {n}/own'))
        shutil.rmtree(f'{W}/{n}/hd'); e.append(seen(f'mkdir {n}/hd'))
    print('  host file in guest-made dir  ',fmt(a)); print('  host dir                     ',fmt(b)); print('  host rename                  ',fmt(c)); print('  guest mkdir after host rmdir ',fmt(e))
    n=f'x{v}'; g(f'mkdir {n}; mkdir {n}/s')
    print('  mkdir existing -> EEXIST      ', 'File exists' in g(f'mkdir {n}/s')[0])
    r=g(f'cd {n}; echo a>A; ln A B; mv A C; mkdir q; mv C q/; echo z>B2; ln -s B2 L; test ! -e A -a ! -e C -a -e q/C -a -e B -a -L L && [ "$(ls | tr "\\n" " ")" = "B B2 L q s " ]; r=$?; ls | tr "\\n" " "; cd /w; (exit $r)'); print('  guest link/rename/symlink     ',r[1]==0,r[0].strip())
    r=g(f'echo hi>{n}/Case; cat {n}/case'); print('  other upper/lower case        ',r[0].strip())
    r=g(f"cd {n}; node -e \"const f=require('fs');let bad=0,N=0;(async()=>{{for(let k=0;k<200;k++){{const r=await Promise.allSettled(Array.from({{length:16}},()=>f.promises.open('r'+k,'wx')));const ok=r.filter(x=>x.status=='fulfilled');if(ok.length!=1)bad++;for(const x of ok)await x.value.close();f.unlinkSync('r'+k);if(f.existsSync('r'+k))bad++;N++}};console.log(N+' O_EXCL races, wrong: '+bad)}})()\"; cd /w"); print('  ',r[0].strip())
    r=g(f'bash -c "set -C; echo q > {n}/ex; echo w > {n}/ex"; echo t>{n}/ex2; echo u>>{n}/ex2; : >{n}/ex; stat -c %s {n}/ex {n}/ex2 | tr "\\n" " "'); print('  noclobber/append/trunc sizes  ',r[0].strip().splitlines()[-1])
g('echo 0 > /par/fast'); subprocess.run(D+['rm','-f','coh'],capture_output=True); shutil.rmtree(W)
