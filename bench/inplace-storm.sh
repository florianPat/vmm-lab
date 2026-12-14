#!/usr/bin/env bash
# Usage: inplace-storm.sh <label> [files]  -- rewrites files in place on the host (same inode, as editors and
# rsync --inplace do, growing them) and counts how many the krun guest still stats with the old size after 1,
# 5 and 65 s. An open would refresh the attributes; PHP's opcache only stats. CSV: label,test,count
set -euo pipefail
lab=$(cd "$(dirname "$0")/.." && pwd)
export PATH=$lab/bin:$PATH
label=$1 n=${2:-2000}
# A new directory each run: the guest keeps names for 60 s and would stat the previous run's files.
d=$lab/inotify-test/inplace-$(date +%s)
mkdir -p "$d"
trap 'rm -rf "$d"' EXIT
python3 -c "
import sys
for i in range(int(sys.argv[2])): open(f'{sys.argv[1]}/f{i}', 'w').write('old-%06d\n' % i)" "$d" "$n"
g() { colima ssh -p krun -- bash -c "$1"; }
# Files by name, never a glob: a READDIRPLUS would refresh every attribute in the directory.
names="cd $d && seq -f f%.0f 0 $((n - 1)) | xargs"
g "sleep 2; $names stat >/dev/null"
python3 -c "
import os, sys
for i in range(int(sys.argv[2])):
    with open(f'{sys.argv[1]}/f{i}', 'r+') as f: f.write('new-and-longer-%06d\\n' % i)" "$d" "$n"
t0=$(date +%s)
for at in 1 5 65; do
  sleep $(( t0 + at - $(date +%s) ))
  echo "$label,inplace_stale_after_${at}s,$(g "$names stat -c %s | grep -c '^11\$' || true")"
done
