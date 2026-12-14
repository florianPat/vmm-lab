#!/usr/bin/env python3
"""Usage: round10-inotify.py <docker-context> <label> [node-image] [reps]

Do watchers in a container see host-side changes on a bind mount? Starts inotifywait (alpine) and a recursive
node fs.watch in containers on a fresh scratch dir, then edits, creates, deletes, renames and creates in a new
subdirectory on the host. Latency = host time from the change until the watcher prints a line naming the file
(arrival time on the host, so guest clock offset does not matter). CSV: label,watcher,op,seen,reps,median_ms,max_ms
"""
import os, shutil, statistics, subprocess, sys, threading, time

ctx, label = sys.argv[1], sys.argv[2]
node_image = sys.argv[3] if len(sys.argv) > 3 else "node:22-alpine"
reps = int(sys.argv[4]) if len(sys.argv) > 4 else 5
timeout = float(os.environ.get("TIMEOUT", "3"))
lab = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
base = os.environ.get("BASE", os.path.join(lab, "inotify-test"))
d = os.path.join(base, f"r10-{label}-{os.getpid()}")
os.makedirs(d)

WATCHERS = {
    "inotifywait": ["alpine:3", "sh", "-c",
                    "apk add -q inotify-tools >/dev/null 2>&1 && inotifywait -m -r -q -e modify,attrib,close_write,"
                    "create,delete,moved_from,moved_to --format '%e %w%f' /w & sleep 2; echo ready; wait"],
    "node-fs.watch": [node_image, "node", "-e",
                      "require('fs').watch('/w',{recursive:true},(e,f)=>console.log(e,f));"
                      "setTimeout(()=>console.log('ready'),1000)"],
}


class Watcher:
    def __init__(self, name, cmd):
        self.name, self.lines, self.lock = name, [], threading.Lock()
        self.cname = f"r10-inotify-{name.replace('.', '')}-{os.getpid()}"
        self.p = subprocess.Popen(["docker", "--context", ctx, "run", "--rm", "--name", self.cname,
                                   "-v", f"{d}:/w"] + cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        threading.Thread(target=self.read, daemon=True).start()

    def read(self):
        for line in self.p.stdout:
            with self.lock:
                self.lines.append((time.monotonic(), line.strip()))

    def wait_for(self, needle, since, limit):
        end = max(since, time.monotonic()) + limit
        while time.monotonic() < end:
            with self.lock:
                for t, l in self.lines:
                    if t >= since and needle in l:
                        return t - since
            time.sleep(0.002)
        return None

    def stop(self):
        subprocess.run(["docker", "--context", ctx, "rm", "-f", self.cname], capture_output=True)


def seed(i):
    """Files the ops of repetition i change, created before the watchers start."""
    for n in (f"edit{i}.txt", f"del{i}.txt", f"ren{i}.txt", f"save{i}.txt"):
        with open(os.path.join(d, n), "w") as f:
            f.write("seed\n")


def atomic_save(path):
    """Write a temp file and rename it over the target, as editors with "safe write" do."""
    tmp = path + ".tmp~"
    with open(tmp, "w") as f:
        f.write("saved\n")
    os.replace(tmp, path)


def ops(i):
    """(op, needle, prepare, action) for repetition i; needles are unique names so lines do not match across ops."""
    e, c, x, r, s = (os.path.join(d, n) for n in (f"edit{i}.txt", f"new{i}.txt", f"del{i}.txt", f"ren{i}.txt", f"sub{i}"))
    return [
        ("edit", f"edit{i}.txt", None, lambda: open(e, "a").write("more\n")),
        ("create", f"new{i}.txt", None, lambda: open(c, "w").write("x\n")),
        ("delete", f"del{i}.txt", None, lambda: os.unlink(x)),
        ("atomic-save", f"save{i}.txt", None, lambda: atomic_save(os.path.join(d, f"save{i}.txt"))),
        ("rename", f"moved{i}.txt", None, lambda: os.rename(r, os.path.join(d, f"moved{i}.txt"))),
        # the new directory gets 0.5 s for the watcher to add it (recursive watchers add subdirs on their create event)
        ("mkdir+create", f"deep{i}.txt", lambda: (os.mkdir(s), time.sleep(0.5)), lambda: open(os.path.join(s, f"deep{i}.txt"), "w").write("x\n")),
    ]


for i in range(reps):
    seed(i)
watchers = [Watcher(n, c) for n, c in WATCHERS.items()]
try:
    for w in watchers:
        if w.wait_for("ready", 0, 120) is None:
            print(f"# {w.name} not ready: {w.lines[-3:]}", file=sys.stderr)
    time.sleep(float(os.environ.get("SETTLE", "1")))
    res = {}
    for i in range(reps):
        for op, needle, pre, act in ops(i):
            time.sleep(0.6)  # beyond Colima mountInotify's 500 ms window
            if pre:
                pre()
            t0 = time.monotonic()
            act()
            for w in watchers:
                lat = w.wait_for(needle, t0, timeout)
                res.setdefault((w.name, op), []).append(lat)
            time.sleep(0.2)
    for (w, op), v in res.items():
        seen = [x * 1000 for x in v if x is not None]
        med = f"{statistics.median(seen):.0f}" if seen else ""
        mx = f"{max(seen):.0f}" if seen else ""
        print(f"{label},{w},{op},{len(seen)},{len(v)},{med},{mx}")
    if os.environ.get("DUMP"):
        for w in watchers:
            print(f"# {w.name}: {[l for _, l in w.lines][:12]}", file=sys.stderr)
finally:
    for w in watchers:
        w.stop()
    shutil.rmtree(d, ignore_errors=True)
