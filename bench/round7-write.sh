#!/usr/bin/env bash
# Usage: round7-write.sh <docker-context> <label> bind|vol
# Write-heavy workloads in a container on a bind mount (inotify-test/r7w) or a named volume (r7w):
# tar extract of the corpus vendor tree (22k files), Symfony-like cache warmup (10k PHP files via temp file +
# rename, then a second warmup over the existing files), npm-like extraction (33k files, gzip) and rm -rf.
# bind only: files the host sees right after each step, and how fast the container sees 100 host rewrites made
# right after the extraction. CSV: label,test,seconds
set -uo pipefail
. "$(dirname "$0")/app.sh"
here=$(cd "$(dirname "$0")" && pwd)
. "$here/round7-lib.sh"
ctx=$1 label=$2 kind=$3
data=$lab/inotify-test/r7data host=$lab/inotify-test/r7w
php=$PHP_IMAGE
d() { docker --context "$ctx" "$@"; }
if [[ $kind == bind ]]; then rm -rf "$host"; mkdir -p "$host"; w="$host"; else d volume rm -f r7w >/dev/null 2>&1; d volume create r7w >/dev/null; w=r7w; fi
mono() { python3 -c 'import time; print(time.monotonic())'; }
t() { # name image command
  local name=$1 img=$2 s e; shift 2
  s=$(mono)
  d run --rm -v "$w:/w" -v "$data:/data:ro" "$img" sh -c "$*" >/dev/null
  e=$(mono)
  echo "$label,$name,$(python3 -c "print('%.2f' % ($e - $s))")"
  if [[ $kind == bind ]]; then echo "$label,${name}_host_files,$(find "$host" -type f | wc -l | tr -d ' ')"; fi
}
warm='$n=0; for($i=0;$i<10000;$i++){ $d="/w/cache/".substr(md5((string)($i%400)),0,2)."/".($i%400); if(!is_dir($d)) mkdir($d,0777,true); $f="$d/C$i.php"; $tmp=tempnam($d,"swap"); file_put_contents($tmp,"<?php return ".var_export(array_fill(0,40+$i%200,"cached-value-$i"),true).";\n"); rename($tmp,$f); $n++; } echo $n;'
t tar_extract_22k vmm-bench 'mkdir -p /w/x && tar -xf /data/tree.tar -C /w/x'
if [[ $kind == bind ]]; then
  # host rewrites 100 extracted files in place right after the extraction; how many does a container still see old?
  python3 - "$host/x/vendor" <<'PY' >/dev/null
import os, sys
fs = sorted(os.path.join(r, f) for r, _, n in os.walk(sys.argv[1]) for f in n if f.endswith(".php"))[:100]
for f in fs:
    open(f, "ab").write(b"\n// r7-host-edit\n")
open("/tmp/r7-edited.txt", "w").write("\n".join(f.replace(sys.argv[1], "/w/x/vendor") for f in fs))
PY
  cp /tmp/r7-edited.txt "$data/edited.txt"
  for delay in 0 1; do
    sleep $delay
    echo "$label,host_edit_stale_after_${delay}s,$(d run --rm -v "$w:/w" -v "$data:/data:ro" vmm-bench sh -c 'n=0; while read f; do tail -c 16 "$f" | grep -q r7-host-edit || n=$((n+1)); done < /data/edited.txt; echo $n')"
  done
fi
t cache_warmup_10k "$php" "php -n -r '$warm'"
t cache_rewarm_10k "$php" "php -n -r '$warm'"
t npm_extract_33k vmm-bench 'mkdir -p /w/n && tar -xzf /data/npm.tgz -C /w/n'
t rm_rf_all vmm-bench 'rm -rf /w/x /w/cache /w/n'
if [[ $kind == vol ]]; then d volume rm r7w >/dev/null; else rm -rf "$host"; fi
