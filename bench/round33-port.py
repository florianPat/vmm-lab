# port.py <context>: ms from `docker start` returning to the first HTTP answer, and from `docker stop` returning to refused
import subprocess,socket,sys,time,statistics as S
D=['docker','--context',sys.argv[1]]; P=18231
def d(*a): return subprocess.run(D+list(a),capture_output=True,text=True)
def http():
    try:
        with socket.create_connection(('127.0.0.1',P),1) as s:
            s.settimeout(1); s.send(b'GET / HTTP/1.0\r\n\r\n'); return s.recv(4)==b'HTTP'
    except OSError: return False
def bound():
    try: socket.create_connection(('127.0.0.1',P),1).close(); return True
    except OSError: return False
def until(f,t=40):
    s=time.time()
    while not f():
        if time.time()-s>t: return float('nan')
        time.sleep(.005)
    return (time.time()-s)*1000
d('rm','-f','pt'); d('create','--name','pt','-p',f'{P}:80','nginx:alpine')
o,c=[],[]
for i in range(6):
    d('start','pt'); o.append(until(http)); d('stop','-t','1','pt'); c.append(until(lambda: not bound()))
d('rm','-f','pt')
print(sys.argv[1],'open ms',[round(x) for x in o],'close ms',[round(x) for x in c])
