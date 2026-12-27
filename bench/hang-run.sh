#!/bin/bash
# Usage: source krtest-env.sh; hang-run.sh <name> <loads> <secs>   starts the test VM (lab lib from KRUN_LAB_LIB),
# runs hang-load.sh with hang-watch.sh, stops early at the first stall (3 failed docker pings or guest network probes in a row) after saving
# krun-hangdiag.sh output, unix socket queues and a usernet goroutine dump, then force-stops the VM.
set -u
name=$1 loads=$2 secs=$3 here=$(cd "$(dirname "$0")" && pwd)
d=$OUT/$name; mkdir -p "$d"
colima start "$P" >"$d/start.log" 2>&1 || { tail -3 "$d/start.log"; exit 1; }
{ echo "lib=$KRUN_LAB_LIB $(shasum -a 256 "$KRUN_LAB_LIB/libkrun.1.dylib" | cut -c1-8)"; ps -o args= -p "$(cat "$INST/krunkit.pid")" | tr ' ' '\n' | grep virtio-net; grep -i -E 'vsock port|vsock forwarder' "$INST/driver.stderr.log" "$INST/ha.stderr.log" | cut -c1-200; } >"$d/setup.txt"
"$here/hang-load.sh" setup >/dev/null
"$here/hang-watch.sh" "$d/watch.csv" & watch=$!
"$here/hang-load.sh" "$loads" "$secs" "$d" >"$d/load.out" 2>&1 & load=$!
fails=0 result=ok t0=$SECONDS
while kill -0 $load 2>/dev/null; do
  sleep 5
  [[ $(tail -1 "$d/watch.csv" | cut -d, -f3,4) != 1,1 ]] && fails=$((fails + 1)) || fails=0
  if ((fails >= 3)); then
    result="stall after $((SECONDS - t0))s (ping_ok/guest_net_ok=$(tail -1 "$d/watch.csv" | cut -d, -f3,4 | tr , /))"
    HANGDIAG_OUT=$d/diag "$here/krun-hangdiag.sh" "$P" >/dev/null 2>&1
    netstat -anv -f unix | grep -E "user-v2_qemu|krunkit:$(cat "$INST/krunkit.pid") " >"$d/unix-queues.txt"
    un=$(pgrep -f "limactl usernet.*$NET/") && kill -QUIT "$un" && sleep 2 && cp "$NET/usernet.user-v2.stderr.log" "$d/usernet-goroutines.log"
    pkill -P $load; kill $load
    break
  fi
done
kill $watch 2>/dev/null
for p in $(pgrep -f 'docker (exec|run|build)'); do ps -o args= -p "$p" | grep -q -E 'ld-|alpine:3.20|hang-build' && kill "$p"; done
cp "$INST/krunkit.log" "$d/krunkit.log" 2>/dev/null
timeout 120 colima stop --force "$P" >"$d/stop.log" 2>&1
echo "$name,$loads,$secs,$result" | tee -a "$OUT/runs.csv"
