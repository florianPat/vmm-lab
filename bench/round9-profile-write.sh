#!/usr/bin/env bash
# Usage: round9-profile-write.sh <label>  -- with a KRUN_FS_PROFILE=1 lab build running: the round 7 write steps on
# the bind mount, one phase each, with libkrun's per-opcode server counts and times and the notifier's FSEvents work.
set -uo pipefail
. "$(dirname "$0")/app.sh"
here=$(cd "$(dirname "$0")" && pwd)
. "$here/round9-lib.sh"
label=$1
log=~/.colima/_lima/colima-krun/krunkit.log
data=$lab/inotify-test/r7data host=$lab/inotify-test/r7w
php=$PHP_IMAGE
out=$r8/profile-write-$label.txt
d() { docker --context colima-krun "$@"; }
warm='$n=0; for($i=0;$i<10000;$i++){ $d="/w/cache/".substr(md5((string)($i%400)),0,2)."/".($i%400); if(!is_dir($d)) mkdir($d,0777,true); $f="$d/C$i.php"; $tmp=tempnam($d,"swap"); file_put_contents($tmp,"<?php return ".var_export(array_fill(0,40+$i%200,"cached-value-$i"),true).";\n"); rename($tmp,$f); $n++; } echo $n;'
phase() { # name image command
  local name=$1 img=$2 from s e; shift 2
  sleep 6; from=$(wc -l <"$log")
  s=$(python3 -c 'import time; print(time.monotonic())')
  d run --rm -v "$host:/w" -v "$data:/data:ro" "$img" sh -c "$*" >/dev/null
  e=$(python3 -c 'import time; print(time.monotonic())')
  sleep 6
  # Each request queue's worker prints its stats with its next request after 5 s; queues follow the vCPU.
  colima ssh -p krun -- sh -c "for c in \$(seq 0 \$((\$(nproc) - 1))); do taskset -c \$c ls $lab/corpus/flush-$RANDOM-\$c; taskset -c \$c cat $lab/README.md; done" >/dev/null 2>&1
  sleep 0.5
  echo "== $name $(python3 -c "print('%.2f' % ($e - $s))") s, host files $(find "$host" -type f | wc -l | tr -d ' ')"
  tail -n +"$((from + 1))" "$log" | grep -E 'lab fs (profile|notify|inline)' | python3 -c '
import sys, collections, re
n = collections.Counter(); t = collections.Counter(); nf = collections.Counter()
names = {1:"LOOKUP",2:"FORGET",3:"GETATTR",4:"SETATTR",9:"MKDIR",10:"UNLINK",11:"RMDIR",12:"RENAME",14:"OPEN",15:"READ",16:"WRITE",18:"RELEASE",20:"FSYNC",25:"FLUSH",27:"OPENDIR",28:"READDIR",29:"RELEASEDIR",34:"ACCESS",35:"CREATE",42:"BATCH_FORGET",44:"READDIRPLUS",45:"RENAME2",22:"GETXATTR",21:"SETXATTR",24:"REMOVEXATTR"}
inl = collections.Counter()
for line in sys.stdin:
    if "lab fs inline" in line:
        for k, v in re.findall(r"(\w+)=([\d.]+)", line.split("inline:")[1]):
            inl[k] += float(v)
        continue
    if "lab fs notify" in line:
        for k, v in re.findall(r"(\w+)=([\d.]+)", line.split("notify:")[1]):
            nf[k] += float(v)
        continue
    w = dict(re.findall(r"(wakes|wake_mean|wake_max|msgs)=([\d.]+)", line))
    if w:
        nf["wakes"] += float(w["wakes"]); nf["wake_ns_sum"] += float(w["wakes"]) * float(w["wake_mean"])
        nf["wake_max_us"] = max(nf["wake_max_us"], float(w["wake_max"]))
    for item in line.split("server[")[1].rstrip().rstrip("]").split():
        op, rest = item.split(":"); c, us = rest.rstrip("us").split("x")
        op = names.get(int(op[2:]), op)
        n[op] += int(c); t[op] += int(c) * float(us)
for op in sorted(n, key=lambda o: -t[o]):
    print(f"  {op:12} {n[op]:8d} x {t[op]/n[op]:6.1f} us = {t[op]/1e6:6.2f} s")
wk = nf.pop("wakes", 0); ws = nf.pop("wake_ns_sum", 0); wm = nf.pop("wake_max_us", 0)
print("  inline: served %g, left to the worker: busy %g, recent %g, deferred/budget %g" % tuple(inl[k] for k in ("msgs", "busy", "recent", "handoff")))
print(f"  server total {sum(t.values())/1e6:.2f} s; worker wakes {wk:g}, notify-to-wake mean {ws/max(wk,1):.1f} us max {wm:.0f} us; notifier: " + " ".join(f"{k}={v:g}" for k, v in nf.items()))'
}
rm -rf "$host"; mkdir -p "$host"
{
  echo "# $label $(date '+%F %T') $(power_state)"
  phase tar_extract vmm-bench 'mkdir -p /w/x && tar -xf /data/tree.tar -C /w/x'
  phase cache_warmup "$php" "php -n -r '$warm'"
  phase cache_rewarm "$php" "php -n -r '$warm'"
  phase npm_extract vmm-bench 'mkdir -p /w/n && tar -xzf /data/npm.tgz -C /w/n'
  phase rm_rf vmm-bench 'rm -rf /w/x /w/cache /w/n'
} | tee "$out"
rm -rf "$host"
