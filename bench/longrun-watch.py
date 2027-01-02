#!/usr/bin/env python3
"""Usage: longrun-watch.py [--report]

Checks the running krun VM once and appends a row to results/longrun/watch.csv; a LaunchAgent runs it every five minutes.
Problems also go to results/longrun/raw/problems.log and raise a notification. --report sums up the rows.
"""
import csv, ctypes, hashlib, json, os, random, struct, subprocess, sys, time
from datetime import datetime
from pathlib import Path

HOME = Path.home()
LAB = HOME / ".krun-lab"
INSTANCE = LAB / "home/_lima/colima-krun"
OUT = Path(__file__).resolve().parent.parent / "results/longrun"
CSV, RAW = OUT / "watch.csv", OUT / "raw"
CANARY = LAB / "watch"
FIELDS = ("time package pid uptime_s answer_ms cpu_s footprint_mb fds datadisk_mb guest_available_mb clock_ms "
          "kernel_errors containers unhealthy restarts oom to_guest_ms to_mac files_compared files_wrong problems").split()
KERNEL = r"BUG:|WARNING:|Oops|blocked for more than|rcu.*stall|I/O error|EXT4-fs error|Out of memory|virtiofs.*(fail|error)"


def run(args, timeout=20, stdin=None):
    done = subprocess.run(args, input=stdin, capture_output=True, text=True, timeout=timeout, errors="surrogateescape")
    if done.returncode:
        raise RuntimeError(f"{args[0]}: {done.stderr.strip()[-200:]}")
    return done.stdout


def footprint_mb(pid):
    """Not with footprint(1): macOS refuses it the process for hours at a time."""
    usage = ctypes.create_string_buffer(1024)
    if ctypes.CDLL("/usr/lib/libproc.dylib").proc_pid_rusage(pid, 0, usage):
        return ""
    return struct.unpack_from("<Q", usage, 16 + 7 * 8)[0] >> 20  # ri_phys_footprint


def guest(script, stdin=None, timeout=20):
    return run(["ssh", "-F", str(INSTANCE / "ssh.config"), "lima-colima-krun", script], timeout, stdin)


def docker(*args):
    return run(["docker", "--context", "colima-krun", *args])


def md5(path):
    try:
        return hashlib.md5(Path(path).read_bytes()).hexdigest()
    except OSError:
        return None


def guest_md5(paths):
    out = guest("xargs -0 md5sum -z 2>/dev/null || true", "".join(p + "\0" for p in paths), 60)
    return {line[34:]: line[:32] for line in out.split("\0") if line}


def changed_or_random_files():
    """Files of the projects that running containers mount, the recently changed ones first."""
    ids = docker("ps", "-q").split()
    if not ids:
        return []
    sources = {m["Source"] for c in json.loads(docker("inspect", *ids)) for m in c["Mounts"] if m["Type"] == "bind"}
    files = []
    for source in sources:
        if not source.startswith(f"{HOME}/") or not Path(source).is_dir():
            continue
        try:
            names = run(["git", "-C", source, "ls-files", "-z"]).split("\0")
            changed = run(["git", "-C", source, "ls-files", "-z", "-m", "-o", "--exclude-standard"]).split("\0")
        except (RuntimeError, subprocess.TimeoutExpired):
            continue
        files += [f"{source}/{n}" for n in changed[:100] + random.sample(names, min(200, len(names))) if n]
    files = [f for f in set(files) if os.path.isfile(f) and not os.path.islink(f) and os.path.getsize(f) < 5_000_000]
    return random.sample(files, min(500, len(files)))


def compare_files(files):
    """Paths whose contents still differ on the second look; the first can meet a file that is being written."""
    for _ in range(2):
        inside = guest_md5(files) if files else {}
        files = [f for f in files if md5(f) not in (None, inside.get(f))]
        if not files:
            break
        time.sleep(2)
    return files


def canary():
    CANARY.mkdir(exist_ok=True)
    token = os.urandom(8).hex()
    path, back = CANARY / "from-mac", CANARY / "from-guest"
    start = time.time()
    path.write_text(token)
    # The loop runs in the guest, so the ssh round trip counts once.
    waited = guest(f"for i in $(seq 200); do [ \"$(cat '{path}')\" = {token} ] && break; sleep 0.01; done; "
                   f"[ \"$(cat '{path}')\" = {token} ] && echo ok; printf {token} >'{back}'")
    return round((time.time() - start) * 1000) if "ok" in waited else None, back.read_text() == token


def snapshot():
    row, problems = dict.fromkeys(FIELDS, ""), []
    row["time"] = datetime.now().isoformat(timespec="seconds")
    found = subprocess.run(["pgrep", "-f", f"krunkit-bin.*{INSTANCE}/"], capture_output=True, text=True).stdout.split()
    if not found:
        return row, ["VM not running"]
    pid = row["pid"] = found[0]
    manifest = LAB / "MANIFEST"
    if manifest.exists():
        row["package"] = manifest.read_text().split("\n")[0].removeprefix("bundle ")
    minutes, seconds = run(["ps", "-o", "time=", "-p", pid]).strip().rsplit(":", 1)
    row["cpu_s"] = round(sum(int(p) * 60 ** (i + 1) for i, p in enumerate(reversed(minutes.split(":")))) + float(seconds))
    row["footprint_mb"] = footprint_mb(int(pid))
    # lsof exits with 1 when it cannot name one of the files.
    row["fds"] = subprocess.run(["lsof", "-nP", "-p", pid], capture_output=True, timeout=60).stdout.count(b"\n") - 1
    row["datadisk_mb"] = (LAB / "home/_lima/_disks/colima-krun/datadisk").stat().st_blocks // 2048

    def step(name, action):
        try:
            action()
        except (RuntimeError, subprocess.TimeoutExpired, OSError, ValueError) as error:
            problems.append(f"{name}: {type(error).__name__} {str(error)[-200:]}")

    def basics():
        guest("true")  # opens the ssh connection, so that answer_ms and clock_ms do not include it
        start = time.time()
        now, up, available = guest("date +%s.%N; cut -d. -f1 /proc/uptime; awk '/MemAvailable/ {print int($2/1024)}' /proc/meminfo").split()
        end = time.time()
        row.update(answer_ms=round((end - start) * 1000), clock_ms=round((float(now) - (start + end) / 2) * 1000),
                   uptime_s=up, guest_available_mb=available)
        if abs(row["clock_ms"]) > 2000:
            problems.append(f"clock differs by {row['clock_ms']} ms")

    def kernel():
        lines = guest(f"sudo journalctl -k -b -o short-iso --no-pager | grep -E '{KERNEL}' | grep -v 'module verification failed' || true").splitlines()
        row["kernel_errors"] = len(lines)
        if len(lines) > last_errors(row):
            problems.append("kernel: " + " | ".join(lines[-5:]))

    def containers():
        ids = docker("ps", "-aq").split()
        all_ = json.loads(docker("inspect", *ids)) if ids else []
        states = [c["State"] for c in all_]
        row.update(containers=sum(s["Running"] for s in states), restarts=sum(c["RestartCount"] for c in all_),
                   unhealthy=sum(s.get("Health", {}).get("Status") == "unhealthy" for s in states),
                   oom=sum(s["OOMKilled"] for s in states))

    def exchange():
        row["to_guest_ms"], row["to_mac"] = canary()
        if row["to_guest_ms"] is None or not row["to_mac"]:
            problems.append(f"file exchange: to guest {row['to_guest_ms']} ms, to Mac {row['to_mac']}")

    def contents():
        files = changed_or_random_files()
        wrong = compare_files(files)
        row.update(files_compared=len(files), files_wrong=len(wrong))
        if wrong:
            problems.append(f"{len(wrong)} files differ in the VM: {wrong[:5]}")

    for name, action in dict(guest=basics, kernel=kernel, docker=containers, exchange=exchange, contents=contents).items():
        step(name, action)
    if not row["answer_ms"]:
        RAW.mkdir(parents=True, exist_ok=True)
        subprocess.run(["sample", pid, "3", "-file", str(RAW / f"hang-{int(time.time())}.txt")], capture_output=True)
    return row, problems


def rows():
    if not CSV.exists():
        return []
    with CSV.open() as file:
        return list(csv.DictReader(file))


def last_errors(row):
    same_vm = [r for r in rows() if r["pid"] == row["pid"] and r["kernel_errors"]]
    return int(same_vm[-1]["kernel_errors"]) if same_vm else 0


def report():
    runs = {}
    for r in rows():
        runs.setdefault((r["package"], r["pid"]), []).append(r)
    for (package, pid), part in runs.items():
        print(f"{package or 'VM off'} {pid}: {part[0]['time']} to {part[-1]['time']}, {len(part)} checks, "
              f"{sum(bool(r['problems']) for r in part)} with problems")
        for field in ("answer_ms", "footprint_mb", "fds", "datadisk_mb", "guest_available_mb", "to_guest_ms", "kernel_errors", "restarts"):
            if values := [float(r[field]) for r in part if r[field]]:
                print(f"  {field:<19} first {values[0]:>8.0f}  median {sorted(values)[len(values) // 2]:>8.0f}  "
                      f"max {max(values):>8.0f}  last {values[-1]:>8.0f}")
        print(f"  files compared {sum(int(r['files_compared'] or 0) for r in part)}, different {sum(int(r['files_wrong'] or 0) for r in part)}")


def main():
    if "--report" in sys.argv:
        return report()
    OUT.mkdir(parents=True, exist_ok=True)
    row, problems = snapshot()
    row["problems"] = len(problems) or ""
    new = not CSV.exists()
    before = rows()
    with CSV.open("a", newline="") as file:
        writer = csv.DictWriter(file, FIELDS)
        if new:
            writer.writeheader()
        writer.writerow(row)
    if problems:
        RAW.mkdir(parents=True, exist_ok=True)
        with (RAW / "problems.log").open("a", errors="surrogateescape") as file:
            file.writelines(f"{row['time']} {p}\n" for p in problems)
        if not (before and before[-1]["problems"]):
            subprocess.run(["osascript", "-e", 'display notification "See results/longrun/raw/problems.log" with title "krun VM: problem found"'])


main()
