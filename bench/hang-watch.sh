#!/bin/bash
# Usage: source krtest-env.sh; hang-watch.sh <csv>   every 2 s: docker API latency and host-side process load
# of the test profile (usernet, ssh mux, hostagent). Runs until killed.
set -u
csv=$1
echo "time,ping_ms,ping_ok,guest_net_ok,usernet_cpu,usernet_rss_mb,usernet_fds,usernet_thr,mux_cpu,mux_fds,ha_cpu,ha_fds,krunkit_cpu" >"$csv"
pidof() { pgrep -f "$1" | head -1; }
st() { # <pid>: cpu,rss_mb
  [[ $1 ]] || { echo ","; return; }
  ps -o %cpu=,rss= -p "$1" | awk '{printf "%s,%d", $1, $2/1024}'
}
fds() { [[ $1 ]] && lsof -n -p "$1" 2>/dev/null | wc -l | tr -d ' '; }
while :; do
  un=$(pidof "limactl usernet.*$NET/") mux=$(pidof "ssh: $INST/ssh.sock") ha=$(pidof "limactl hostagent.*$INST/")
  kr=$(cat "$INST/krunkit.pid" 2>/dev/null)
  t0=$(perl -MTime::HiRes=time -e 'printf "%d", time*1000')
  ok=0; timeout 10 curl -s --unix-socket "$COLIMA_HOME/$P/docker.sock" http://d/_ping >/dev/null && ok=1
  t1=$(perl -MTime::HiRes=time -e 'printf "%d", time*1000')
  net=0; timeout 8 docker exec ld-out wget -q -T 4 -O /dev/null http://host.lima.internal:28090/ 2>/dev/null && net=1
  thr=$([[ $un ]] && ps -M -p "$un" | tail -n +2 | wc -l | tr -d ' ')
  echo "$(date +%T),$((t1 - t0)),$ok,$net,$(st "$un"),$(fds "$un"),$thr,$(st "$mux" | cut -d, -f1),$(fds "$mux"),$(st "$ha" | cut -d, -f1),$(fds "$ha"),$(st "$kr" | cut -d, -f1)" >>"$csv"
  sleep 2
done
