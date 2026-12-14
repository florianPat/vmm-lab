import os, sys, time
root = sys.argv[1]
dirs = []
for dp, dn, fn in os.walk(root):
    st = os.lstat(dp)
    dirs.append((st.st_dev, st.st_ino, fn + dn))
n = sum(len(x[2]) for x in dirs)
t = time.perf_counter()
for dev, ino, names in dirs:
    for name in names:
        os.lstat(f"/.vol/{dev}/{ino}/{name}")
dt = time.perf_counter() - t
t = time.perf_counter()
for dev, ino, names in dirs:
    for name in names:
        pass
base = time.perf_counter() - t
t = time.perf_counter()
for dp, dn, fn in os.walk(root):
    for name in fn + dn:
        os.lstat(os.path.join(dp, name))
dt2 = time.perf_counter() - t
print(f"entries={n} volfs_lstat={(dt-base)/n*1e6:.2f}us path_lstat_walk={dt2/n*1e6:.2f}us")
