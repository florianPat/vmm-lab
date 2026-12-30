#!/usr/bin/env python3
"""Usage: fs-semantics.py <directory>
Runs file operations, also ones that must fail, and prints one line for each result. Run in a container on a bind mount
and on a named volume: ext4 is the reference, so both outputs must be equal."""
import errno, hashlib, mmap, os, sys

root = sys.argv[1] + '/fs-semantics'
os.mkdir(root); os.chdir(root)


def show(name, action):
    try:
        result = action()
    except OSError as e:
        result = errno.errorcode[e.errno]
    print(f'{name}: {result}')


def write(path, data, flags=os.O_CREAT | os.O_TRUNC):
    fd = os.open(path, os.O_WRONLY | flags, 0o644)
    try:
        return os.write(fd, data)
    finally:
        os.close(fd)


def read(path):
    with open(path, 'rb') as f:
        data = f.read()
    return len(data), hashlib.md5(data).hexdigest()


def grow(path, how):
    write(path, b'x' * 5000); read(path)
    how(path)
    return read(path)


def write_beyond(path):
    fd = os.open(path, os.O_WRONLY); os.pwrite(fd, b'end', 20000); os.close(fd)


def allocate(path):
    fd = os.open(path, os.O_WRONLY); os.posix_fallocate(fd, 0, 30000); os.close(fd)


def mapped(path):
    write(path, b'a' * 10000)
    with open(path, 'r+b') as f, mmap.mmap(f.fileno(), 0) as m:
        m[4090:4100] = b'0123456789'; m.flush()
    return read(path)


def copy_range(count, offset):
    write('from', bytes(range(256)) * 256); write('to', b'z' * 9000); read('to')
    a, b = os.open('from', os.O_RDONLY), os.open('to', os.O_WRONLY)
    try:
        n = os.copy_file_range(a, b, count, 100, offset)
    finally:
        os.close(a); os.close(b)
    return n, read('to')


for size in (0, 1, 4095, 4096, 4097, 65536, 131073, 3_000_000):
    show(f'write {size}', lambda: write(f'f{size}', b'k' * size))
    show(f'read {size}', lambda: read(f'f{size}'))
show('grow by truncate', lambda: grow('g1', lambda p: os.truncate(p, 12000)))
show('grow by write', lambda: grow('g2', write_beyond))
show('grow by fallocate', lambda: grow('g3', allocate))
show('shrink', lambda: grow('g4', lambda p: os.truncate(p, 10)))
show('append', lambda: grow('g5', lambda p: write(p, b'more', os.O_APPEND)))
show('mmap', lambda: mapped('m'))
show('copy_file_range', lambda: copy_range(30000, 0))
show('copy_file_range inside', lambda: copy_range(777, 4000))
show('open missing', lambda: os.open('missing', os.O_RDONLY))
show('stat missing', lambda: os.stat('missing').st_size)
show('create exclusive', lambda: write('m', b'', os.O_CREAT | os.O_EXCL))
show('name of 255', lambda: write('n' * 255, b'1'))
show('name of 256', lambda: write('n' * 256, b'1'))
show('mkdir', lambda: os.mkdir('d'))
show('mkdir again', lambda: os.mkdir('d'))
show('write to directory', lambda: write('d', b'1', 0))
show('rmdir of file', lambda: os.rmdir('m'))
show('file as directory', lambda: os.stat('m/x'))
show('file in directory', lambda: write('d/x', b'1'))
show('rmdir not empty', lambda: os.rmdir('d'))
show('rename', lambda: os.rename('d/x', 'd/y'))
show('rename over', lambda: (write('d/z', b'22'), os.rename('d/y', 'd/z'), read('d/z'))[-1])
show('rename missing', lambda: os.rename('missing', 'd/q'))
show('hard link', lambda: (os.link('m', 'l'), os.stat('l').st_nlink)[-1])
show('symlink', lambda: (os.symlink('m', 's'), os.readlink('s'), read('s'))[1:])
show('dangling symlink', lambda: (os.symlink('nowhere', 'ds'), os.stat('ds')))
show('symlink again', lambda: os.symlink('m', 's'))
show('chmod', lambda: (os.chmod('m', 0o640), oct(os.stat('m').st_mode))[-1])
show('utime', lambda: (os.utime('m', ns=(1_000_000_000, 2_000_000_000)), os.stat('m').st_mtime_ns)[-1])
show('unlink while open', lambda: (lambda f: (os.unlink('f1'), len(f.read()), os.path.exists('f1'), f.close())[1:3])(open('f1', 'rb')))
show('unlink missing', lambda: os.unlink('missing'))
show('xattr', lambda: (os.setxattr('m', 'user.a', b'v' * 100), len(os.getxattr('m', 'user.a')), os.listxattr('m'))[1:])
show('xattr missing', lambda: os.getxattr('m', 'user.none'))
os.mkdir('many')
for i in range(3000):
    write(f'many/entry-with-a-long-name-{i:05d}', b'%d' % i)
show('list 3000', lambda: hashlib.md5(' '.join(sorted(os.listdir('many'))).encode()).hexdigest())
show('read 3000', lambda: hashlib.md5(b''.join(open('many/' + n, 'rb').read() for n in sorted(os.listdir('many')))).hexdigest())
show('remove 3000', lambda: ([os.unlink('many/' + n) for n in os.listdir('many')], os.listdir('many'), os.rmdir('many'))[1])
