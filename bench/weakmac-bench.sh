#!/usr/bin/env bash
# Usage: weakmac-bench.sh vmm|krun-full|krun-nopoll <label>
# One round-5 style run (micro, bench-fs, after-pause requests, per-op latency) with the VM processes pinned to
# the efficiency cores. krun runs restart the VM first, as run-nolando.sh does; vmm runs reuse the running VM.
set -uo pipefail
. "$(dirname "$0")/app.sh"
here=$(cd "$(dirname "$0")" && pwd)
. "$here/weakmac-lib.sh"
mode=$1 label=$2 res=$lab/results
power_gate "$label"
if [[ $mode == vmm ]]; then
  ctx=desktop-linux eng=vmm
else
  ctx=colima-krun eng=krun
  if [[ $mode == krun-full ]]; then halt=50 poll=50; else halt=0 poll=0; fi
  for _ in 1 2 3; do
    KRUN_HALT_POLL_US=$halt KRUN_FS_NOTIFY=1 KRUN_FS_ATTR_TIMEOUT_MS=60000 KRUN_FS_ENTRY_TIMEOUT_MS=60000 \
      KRUN_FS_CACHE=always KRUN_FS_QUEUES=4 "$here/restart-krun.sh" lab >/dev/null 2>&1 && break
  done
  colima ssh -p krun -- sudo sh -c "echo $poll > /sys/module/virtiofs/parameters/poll_us"
  echo "# $label guest poll_us=$(colima ssh -p krun -- cat /sys/module/virtiofs/parameters/poll_us) $(grep -h 'halt' ~/.colima/_lima/colima-krun/krunkit.log | tail -1)" >&2
fi
d() { docker --context "$ctx" "$@"; }
pin "$eng"
d start $(d ps -aq --filter name="$APP") >/dev/null
d restart "$APP-apache-1" >/dev/null
sleep 5
python3 "$here/weakmac-cores.py" 8 | sed "s/^/# $label cores during micro: /" >>"$wres/cores.log" &
"$here/micro.sh" "$ctx" "$label" | tee -a "$res/micro.csv"
wait
"$here/bench-fs.sh" "$ctx" "$label" | tee -a "$res/knobs.csv"
"$here/pause-bench.sh" "$ctx" "$label" | tee -a "$res/pause.csv"
if [[ $eng == krun ]]; then
  "$here/lat.sh" "$label" >/dev/null
else
  d run --rm --privileged -v "$lab/lat:/lat" -v "$lab/tools:/t:ro" alpine sh -c \
    'echo 3 > /proc/sys/vm/drop_caches; /t/lat-linux-arm64 /lat 20000' >"$res/lat-$label.txt"
fi
grep -E 'getattr|open_close' "$res/lat-$label.txt"
for p in $(vm_pids "$eng"); do
  n=$(ps -o comm= -p "$p"); n=${n##*/}
  echo "$label,footprint,$n[$p],$(footprint -p "$p" 2>/dev/null | grep -oE 'Footprint: [0-9.]+ [KMG]B' | head -1 | cut -d' ' -f2-),rss_kb $(ps -o rss= -p "$p")"
done >>"$wres/memory.csv"
echo "$label,host_mem,$(host_mem)" >>"$wres/memory.csv"
echo "$label,power,$(power_state)" >>"$wres/memory.csv"
