#!/usr/bin/env bash
# Usage: round20-write.sh native|bind|vol <label>  -- create/delete-heavy workloads. Same file set everywhere:
# tar_noad = the corpus vendor tree (22,065 files, 4,671 dirs) without the 26,752 AppleDouble (._*) entries that
# tree.tar also holds (macOS bsdtar folds them into xattrs, GNU tar writes them as files), npm_extract_33k (33,340
# files, gzip), rm_rf_noad of both. Containers (bind, vol) then also run the round 18 sequence: tar_extract_22k with
# the ._* files (48,817 files), npm again, rm_rf_all. native runs bsdtar/rm in a scratch dir on the host volume
# (inotify-test/r20w, deleted afterwards); bind/vol run GNU tar/rm in a container on the krun VM (bind mount of the
# same dir, or a named volume). noop = docker run of `true`, the per-step container cost.
# bind only: how many of 100 files the host rewrote right after the extraction a new container still sees old.
# TRACE=<csv>: per step FUSE request counts and summed guest round trips (round20-trace.sh) appended to <csv> as
# label,test,opcode,count,rtt_n,rtt_sum_us (round trips only of the first 131,072 requests; timings of such runs include the tracing cost).
# CSV: label,test,seconds
set -uo pipefail
lab=$(cd "$(dirname "$0")/.." && pwd)
kind=$1 label=$2
data=$lab/inotify-test/r7data host=$lab/inotify-test/r20w
d() { docker --context "${CTX:-colima-krun}" "$@"; }
mono() { python3 -c 'import time; print(time.monotonic())'; }
case $kind in
  # --no-mac-metadata: bsdtar's default per-file copyfile metadata restore triples the time; GNU tar does none.
  native) rm -rf "$host"; mkdir -p "$host"; run() { W=$host D=$data TARX='tar --no-mac-metadata' sh -c "$1"; } ;;
  bind) rm -rf "$host"; mkdir -p "$host"; run() { d run --rm -e W=/w -e D=/data -e TARX=tar -v "$host:/w" -v "$data:/data:ro" vmm-bench sh -c "$1"; } ;;
  vol) d volume rm -f r20w >/dev/null 2>&1; d volume create r20w >/dev/null
    run() { d run --rm -e W=/w -e D=/data -e TARX=tar -v r20w:/w -v "$data:/data:ro" vmm-bench sh -c "$1"; } ;;
  *) echo "unknown kind $kind" >&2; exit 2 ;;
esac
t() { # name command
  local s e
  [[ -n ${TRACE:-} ]] && colima ssh -p krun -- sudo bash "$lab/bench/round20-trace.sh" clear
  s=$(mono); run "$2" 2>&1 >/dev/null | grep -v "^tar: Ignoring unknown extended header" >&2; e=$(mono)
  echo "$label,$1,$(python3 -c "print('%.2f' % ($e - $s))")"
  [[ -n ${TRACE:-} ]] && colima ssh -p krun -- sudo bash "$lab/bench/round20-trace.sh" show |
    awk -v p="$label,$1" '$1 == "count" { n[$2] = $3 } $1 == "lat" { m[$2] = $3; l[$2] = $4 } END { for (o in n) print p "," o "," n[o] "," m[o] "," l[o] }' >>"$TRACE"
}
[[ $kind != native ]] && t noop true
t tar_noad 'mkdir -p $W/y && $TARX --exclude="._*" -xf $D/tree.tar -C $W/y'
t npm_extract_33k 'mkdir -p $W/n && $TARX -xzf $D/npm.tgz -C $W/n'
[[ $kind == native ]] && echo "$label,files_after_extract,$(find "$host" -type f | wc -l | tr -d ' ')"
t rm_rf_noad 'rm -rf $W/y $W/n'
[[ $kind == native ]] && { rm -rf "$host"; exit 0; }
t tar_extract_22k 'mkdir -p $W/x && $TARX -xf $D/tree.tar -C $W/x'
if [[ $kind == bind ]]; then
  python3 - "$host/x/vendor" "$host/edited.txt" <<'PY'
import os, sys
fs = sorted(os.path.join(r, f) for r, _, n in os.walk(sys.argv[1]) for f in n if f.endswith(".php"))[:100]
for f in fs:
    open(f, "ab").write(b"\n// r20-host-edit\n")
open(sys.argv[2], "w").write("\n".join(f.replace(sys.argv[1], "/w/x/vendor") for f in fs))
PY
  echo "$label,host_edit_stale_after_0s,$(run 'n=0; while read f; do tail -c 16 "$f" | grep -q r20-host-edit || n=$((n+1)); done < /w/edited.txt; echo $n')"
fi
t npm_extract_33k_2 'mkdir -p $W/n && $TARX -xzf $D/npm.tgz -C $W/n'
t rm_rf_all 'rm -rf $W/x $W/n'
if [[ $kind == vol ]]; then d volume rm r20w >/dev/null; else rm -rf "$host"; fi
