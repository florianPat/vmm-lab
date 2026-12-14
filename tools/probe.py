#!/usr/bin/env python3
"""Usage: probe.py <docker-context> <dir> <seconds> <label>
Rewrites <dir>/probe in place every 2 s and measures how long a container that bind-mounts <dir> takes to
see the new content (cached for long, so only a host change notification makes it visible).
Prints label,probe,count,median_s,max_s,missed."""
import os, statistics, subprocess, sys, threading, time

ctx, d, secs, label = sys.argv[1], sys.argv[2], float(sys.argv[3]), sys.argv[4]
path = os.path.join(d, "probe")
open(path, "w").write("t0\n")
name = "r6-probe"
subprocess.run(["docker", "--context", ctx, "rm", "-f", name], capture_output=True)
subprocess.run(["docker", "--context", ctx, "run", "-d", "--name", name, "-v", f"{d}:/t", "alpine", "sleep", "infinity"],
               check=True, capture_output=True)
time.sleep(2)
watch = subprocess.Popen(["docker", "--context", ctx, "exec", name, "sh", "-c",
                          'last=; while :; do t=$(cat /t/probe); [ "$t" != "$last" ] && echo "$t" && last=$t; usleep 5000; done'],
                         stdout=subprocess.PIPE, text=True)
written, delays = {}, []
def reader():
    for line in watch.stdout:
        tok = line.strip()
        if tok in written:
            delays.append(time.time() - written.pop(tok))
threading.Thread(target=reader, daemon=True).start()
end, i = time.time() + secs, 0
while time.time() < end:
    i += 1
    tok = f"t{i}"
    with open(path, "r+") as f:  # same inode, like an editor saving in place
        f.write(tok + "\n"); f.truncate()
    written[tok] = time.time()
    time.sleep(2)
time.sleep(3)
watch.kill()
subprocess.run(["docker", "--context", ctx, "rm", "-f", name], capture_output=True)
missed = len(written)
med = statistics.median(delays) if delays else float("nan")
print(f"{label},probe,{len(delays)},{med:.3f},{max(delays) if delays else float('nan'):.3f},{missed}")
