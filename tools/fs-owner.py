#!/usr/bin/env python3
"""Usage: fs-owner.py <directory on a bind mount>
Prints owner and mode of files as root, uid 33 and uid 1000 see them, in changing order, and what each may do with them.
Every user must see the files as their own, or Git reports "dubious ownership". Run as root in a container with Git.
The directory must hold fs-owner/ with repo (a Git repository), host600, host644 and host755. Exit code 1: a FAIL line."""
import errno, os, stat, subprocess, sys, time

root = sys.argv[1] + '/fs-owner'
failed = []


def as_user(uid, action):
    r, w = os.pipe()
    pid = os.fork()
    if pid == 0:
        os.setgroups([]); os.setresgid(uid, uid, uid); os.setresuid(uid, uid, uid)
        try:
            result = action()
        except OSError as e:
            result = errno.errorcode[e.errno]
        os.write(w, str('ok' if result is None else result).encode())
        os._exit(0)
    os.close(w); os.waitpid(pid, 0)
    with os.fdopen(r) as f:
        return f.read()


def look(path):
    s = os.lstat(path)
    return f'{s.st_uid}:{s.st_gid} {stat.S_IMODE(s.st_mode):o}'


def git():
    r = subprocess.run(['git', '-C', 'repo', 'status', '-s'], capture_output=True, text=True, env={'PATH': os.environ['PATH'], 'HOME': '/nowhere'})
    return 'ok' if r.returncode == 0 else r.stderr.split('\n')[0]


def show(name, action, order=(0, 33, 1000, 33, 0)):
    results = [(u, as_user(u, action)) for u in order]
    print(f'{name}: ' + ' | '.join(f'{u}: {r}' for u, r in results))
    for u, r in results:
        owner = r.split(' ')[0]
        if r not in ('ok', 'True') and owner not in (f'{u}', f'{u}:{u}'):
            failed.append(f'{name.strip()} as {u}: {r}')


def together(seconds=4):
    """Three users at the same time: nobody may be refused because another one asked in between."""
    pids = []
    for u in (0, 33, 1000):
        pid = os.fork()
        if pid == 0:
            os.setgroups([]); os.setresgid(u, u, u); os.setresuid(u, u, u)
            end, bad = time.monotonic() + seconds, 0
            while time.monotonic() < end:
                try:
                    open('host600', 'r+').close(); os.chmod('host755', 0o755)
                    create(f'tree/t{u}'); os.unlink(f'tree/t{u}')
                    bad += os.stat('host644').st_uid != u
                except OSError:
                    bad += 1
            os._exit(min(bad, 255))
        pids.append(pid)
    return sum(os.waitstatus_to_exitcode(os.waitpid(p, 0)[1]) for p in pids)


def create(path, mode=0o644):
    os.close(os.open(path, os.O_CREAT | os.O_WRONLY | os.O_EXCL, mode))


def fstat():
    fd = os.open('host644', os.O_RDONLY)
    return os.fstat(fd).st_uid


def noatime():
    os.close(os.open('host644', os.O_RDONLY | os.O_NOATIME))


os.chdir(root)  # made on the Mac: repo, host600, host644, host755
os.umask(0o022)
show('git', git, (0, 33, 1000, 0, 1000))
for f in ('.', 'host600', 'host644', 'host755', 'repo/.git'):
    show(f, lambda: look(f))
show('fstat', fstat)
for u in (0, 33, 1000):
    print(f'created by {u}: {as_user(u, lambda: create(f"by{u}"))}')
    show(f'  by{u}', lambda: look(f'by{u}'), (u, 0, 33, 1000, u))
    show(f'  chmod 600 by{u}', lambda: os.chmod(f'by{u}', 0o600), (1000,))
    show(f'  by{u}', lambda: look(f'by{u}'))
    show(f'  read by{u}', lambda: open(f'by{u}').close())
    show(f'  write by{u}', lambda: open(f'by{u}', 'a').close())
    os.chmod(f'by{u}', 0o644)
show('chown to self', lambda: os.chown('host644', os.getuid(), os.getgid()))
show('chown to 5', lambda: os.chown('by33', 5, 5))
show('after chown', lambda: look('by33'))
show('utime', lambda: os.utime('host644', (1, 1)))
print('O_NOATIME (refused for users on Docker Desktop too):', *(as_user(u, noatime) for u in (0, 33)))
show('access W', lambda: os.access('host644', os.W_OK))
show('hard link', lambda: os.link('host644', f'link{os.getuid()}'), (0, 33, 1000))
os.mkdir('sticky'); os.chmod('sticky', 0o1777)
for u in (0, 33, 1000):
    as_user(u, lambda: create(f'sticky/{u}'))
show('sticky: delete the file of 1000 or 33', lambda: os.unlink('sticky/1000' if os.getuid() == 33 else 'sticky/33'), (33, 1000))
os.mkdir('tree'); create('tree/a')
show('copy with cp -a', lambda: subprocess.run(['cp', '-a', 'tree', f'tree{os.getuid()}'], capture_output=True, text=True).stderr.strip() or 'ok', (33, 1000))
show('container /etc/passwd', lambda: look('/etc/passwd'), (0,))
bad = together()
print(f'three users at once: {bad} errors')
if bad:
    failed.append('three users at once')
print(*(f'FAIL {f}' for f in failed), sep='\n')
sys.exit(bool(failed))
