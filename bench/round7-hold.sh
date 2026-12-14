#!/usr/bin/env bash
# Usage: round7-hold.sh <docker-context> notify|long|epoch <label>
# A container process holds 8 files open and mmapped (tools/holdprobe.c) while the host changes them in place,
# grows them, truncates them and replaces them by rename. epoch: the krun notify agent is stopped before the
# change and started 3 s after it, so the guest only gets the INC_EPOCH sent on reconnect. long: as notify, but the
# holder runs 100 s, past the 60 s attribute timeout. B/ files are opened by a second container 5 s after the change
# (or the agent restart), A/ files only at the end; separate directories, as a readdirplus refreshes every entry.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
lab=$(cd "$here/.." && pwd)
export PATH=$lab/bin:$lab/lima/_output/bin:$PATH
ctx=$1 mode=$2 label=$3
out=$lab/results/round7/hold-$label.log
dir=$lab/inotify-test/r7hold
d() { docker --context "$ctx" "$@"; }
now() { python3 -c 'import time; print("%.3f" % time.time())'; }
log() { echo "$(now) host $*" >>"$out"; }
check() { # a fresh process in another container opens and stats the files
  local t; t=$(now)
  d run --rm -v "$dir:/m" vmm-bench sh -c "for f in /m/$1/*; do echo \"\$f \$(stat -c 'size=%s mtime=%Y' \$f) head=\$(head -c 8 \$f)\"; done" | sed "s/^/$t other /" >>"$out"
}
d rm -f r7hold >/dev/null 2>&1 || true
rm -rf "$dir"; mkdir -p "$dir"
: >"$out"
echo "# $label ctx=$ctx mode=$mode $(pmset -g batt | grep -o '[0-9]*%; [a-z]*') lowpowermode $(pmset -g | awk '/lowpowermode/{print $2}')" >>"$out"
python3 - "$dir" <<'PY'
import sys
import os
for s in "AB":
    os.mkdir(f"{sys.argv[1]}/{s}")
    for k in ("inplace", "grow", "trunc", "rename"):
        open(f"{sys.argv[1]}/{s}/{k}", "wb").write(b"v1-orig!".ljust(4096, b".") + b"P1v1orig".ljust(4096, b"."))
PY
sleep 1
secs=20; [[ $mode != notify ]] && secs=100
d run -d --name r7hold -v "$dir:/m" -v "$lab/tools:/t:ro" vmm-bench sh -c "/t/holdprobe-linux-arm64 50 $secs /m/A/* /m/B/*" >/dev/null
sleep 3
a=$(now); g=$(d exec r7hold date +%s.%N); b=$(now)
log "clock: guest minus host = $(python3 -c "print('%.3f' % ($g - ($a + $b) / 2))") s (exec round trip $(python3 -c "print('%.3f' % ($b - $a))") s)"
if [[ $mode == epoch ]]; then
  colima ssh -p krun -- sudo systemctl stop krun-notify-agent
  log "agent stopped"; sleep 1
fi
log "change"
python3 - "$dir" <<'PY'
import os, sys
for s in "AB":
    p = f"{sys.argv[1]}/{s}/"
    with open(p + "inplace", "r+b") as f:
        f.write(b"v2-inpl!"); f.seek(4096); f.write(b"P1v2inpl")
    open(p + "grow", "wb").write(b"v2-grow!".ljust(4096, b"g") + b"P1v2grow".ljust(8192, b"g"))
    os.truncate(p + "trunc", 100)
    open(p + "rename.tmp", "wb").write(b"v2-renm!".ljust(4096, b"r") + b"P1v2renm".ljust(1904, b"r"))
    os.rename(p + "rename.tmp", p + "rename")
PY
log "changed"
if [[ $mode == epoch ]]; then
  sleep 3
  colima ssh -p krun -- sudo systemctl start krun-notify-agent
  log "agent started"
fi
sleep 5
check B
if [[ $mode != notify ]]; then sleep 72; else sleep 4; fi
check A
d wait r7hold >/dev/null
d logs r7hold >>"$out" 2>&1
d rm r7hold >/dev/null
sort -n -o "$out" "$out"
