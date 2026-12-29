# perm.py [context] [fast]: changes made on the Mac to a directory the guest knows, and names that differ in case
import subprocess,os,time,shutil,sys
W=os.path.expanduser('~/projects/vmm-lab/results/r33/perm'); C=sys.argv[1]; F=sys.argv[2:]
D=['docker','--context',C]
shutil.rmtree(W,ignore_errors=True); os.makedirs(W); subprocess.run(D+['rm','-f','perm'],capture_output=True)
subprocess.run(D+['run','-d','--name','perm','--privileged','-v',W+':/w']+(['-v','/sys/module/virtiofs/parameters:/par'] if F else [])+['alpine:3','sleep','9999'],capture_output=True)
def g(c,u='0'):
    r=subprocess.run(D+['exec','-u',u,'perm','sh','-c',c],capture_output=True,text=True); return (r.stdout+r.stderr).strip().replace('\n',' | ')
if F: g(f'echo {F[0]} > /par/fast')
uid=str(os.getuid())
print(g('mkdir /w/d; ls -la /w; chmod 777 /w/d; touch /w/d/a'))
print('user creates           ',g('touch /w/d/b && echo ok',uid))
os.chmod(W+'/d',0o555); time.sleep(.2)
print('after host chmod 555   ',g('stat -c %a /w/d; touch /w/d/c && echo CREATED',uid))
os.chmod(W+'/d',0o755); time.sleep(.2)
print('after host chmod 755   ',g('stat -c %a /w/d; touch /w/d/c && echo ok',uid))
g('chmod 500 /w/d'); print('after guest chmod 500  ',g('touch /w/d/e && echo CREATED',uid),oct(os.stat(W+'/d').st_mode&0o777)); g('chmod 755 /w/d')
print('case in new dir        ',g('mkdir /w/n; echo x > /w/n/Foo; cat /w/n/foo; cat /w/n/FOO; cat /w/n/bar'))
print('case mkdir/rename      ',g('mkdir /w/n/Sub; ls -d /w/n/sub; mv /w/n/Foo /w/n/Other; cat /w/n/oTHER; cat /w/n/foo'))
print('unicode                ',g('mkdir /w/u; echo y > /w/u/$(printf "\\303\\204b"); cat /w/u/$(printf "\\303\\244B"); echo k > /w/u/$(printf "\\342\\204\\252x"); cat /w/u/kx'))
open(W+'/n/hostfile','w').write('h'); time.sleep(.2); print('host file in new dir   ',g('cat /w/n/hostfile /w/n/HOSTFILE'))
print('chown                  ',g('mkdir /w/o; chown 1234 /w/o; stat -c %u /w/o; touch /w/o/x; stat -c %u /w/o'))
if F: g('echo 0 > /par/fast')
subprocess.run(D+['rm','-f','perm'],capture_output=True); shutil.rmtree(W)
