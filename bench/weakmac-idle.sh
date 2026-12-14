#!/usr/bin/env bash
# Usage: weakmac-idle.sh vmm|krun <label> <seconds>
# Idle window with the bench containers running and the VM pinned: idle2.sh (host per process, guest per
# process), krunkit per thread (tools/threadcpu.py), and top's energy impact (POWER) averaged per process.
set -uo pipefail
. "$(dirname "$0")/app.sh"
here=$(cd "$(dirname "$0")" && pwd)
. "$here/weakmac-lib.sh"
eng=$1 label=$2 secs=$3 out=$wres/idle.csv
if [[ $eng == vmm ]]; then ctx=desktop-linux; else ctx=colima-krun; fi
d() { docker --context "$ctx" "$@"; }
pin "$eng"
d start $(d ps -aq --filter name="$APP") >/dev/null
sleep 60
power_gate "$label"
echo "# $(date '+%F %T') $label: $(power_state)" >>"$out"
pids=$(vm_pids "$eng")
args=(); for p in $pids; do args+=(-pid "$p"); done
top -l $((secs / 30 + 1)) -s 30 -stats pid,command,cpu,power "${args[@]}" >"$wres/top-$label.txt" &
tp=$!
if [[ $eng == krun ]]; then
  kp=$(pgrep -f 'bin/krunkit .*colima-krun' | head -1)
  python3 "$lab/tools/threadcpu.py" "$kp" >"$wres/t0-$label.json"
fi
"$here/idle2.sh" "$eng" "$label" "$secs" >>"$out"
if [[ $eng == krun ]]; then
  python3 "$lab/tools/threadcpu.py" "$kp" >"$wres/t1-$label.json"
  python3 "$lab/tools/threadcpu.py" diff "$wres/t0-$label.json" "$wres/t1-$label.json" "$secs" "$label" >>"$out"
fi
wait $tp
# first top sample has no interval yet; POWER summed over the VM processes, averaged over the rest
awk -v l="$label" '/^PID/{s++; next} s>1 && $1 ~ /^[0-9]+$/ {p[s]+=$NF; c[s]+=$(NF-1)} END{for(i in p){n++; tp+=p[i]; tc+=c[i]} printf "%s,top_energy_impact_avg,%.1f\n%s,top_cpu_avg,%.1f\n", l, tp/n, l, tc/n}' "$wres/top-$label.txt" >>"$out"
echo "# end $label: $(power_state)" >>"$out"
