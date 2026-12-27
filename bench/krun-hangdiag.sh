#!/bin/bash
# Usage: krun-hangdiag.sh [PROFILE]   run while docker hangs, before restarting the VM.
# Records which layer is stuck (docker socket, ssh mux, usernet, guest sshd) and saves the usernet log,
# which the next colima start deletes. Read-only; every probe has a timeout.
set -u
profile=${1:-krun}
home=${COLIMA_HOME:-$HOME/.krun-lab/home}
inst=$home/_lima/colima-$profile
net=$home/_lima/_networks/user-v2
out=${HANGDIAG_OUT:-$(cd "$(dirname "$0")/.." && pwd)/results/hang}/$(date +%Y%m%d-%H%M%S)
mkdir -p "$out"
port=$(awk '$1=="Port"{print $2; exit}' "$inst/ssh.config")
probe() { local name=$1; shift; local t0=$SECONDS; timeout "$@" >"$out/$name.out" 2>&1; echo "$name exit=$? $((SECONDS - t0))s" | tee -a "$out/summary.txt"; }
exec 2>>"$out/summary.txt"
date | tee "$out/summary.txt"
probe docker_ps 8 docker --context "colima-$profile" ps
probe docker_ping 8 curl -s --unix-socket "$home/$profile/docker.sock" http://d/_ping
probe ssh_mux_check 5 ssh -S "$inst/ssh.sock" -O check dummy
probe usernet_banner 5 bash -c "exec 3<>/dev/tcp/127.0.0.1/$port; head -c 30 <&3"
probe ssh_no_mux 15 ssh -F "$inst/ssh.config" -o ControlPath=none -o ControlMaster=no "lima-colima-$profile" 'uptime; free -m; cat /proc/pressure/cpu /proc/pressure/io /proc/pressure/memory; sudo ss -s; systemctl is-active docker containerd; timeout 5 sudo docker ps -q | wc -l; sudo dmesg | tail -40'
[[ $profile == krun ]] && probe forward_27002 5 nc -z localhost 27002
for p in "krunkit.*$inst/" "limactl hostagent.*$inst/" "limactl usernet.*$net/" "ssh: $inst/ssh.sock"; do
  for pid in $(pgrep -f "$p"); do
    { ps -o pid,stat,%cpu,rss,command -p "$pid"; lsof -n -p "$pid" | wc -l; } >>"$out/procs.txt" 2>&1
    sample "$pid" 3 -file "$out/sample-$pid.txt" >/dev/null 2>&1
  done
done
netstat -anv -p tcp | grep -E "\.$port |Proto" >"$out/netstat-ssh.txt"
cp "$net"/*.log "$inst"/ha.stderr.log "$inst"/krunkit.log "$out/" 2>/dev/null
pmset -g batt >>"$out/summary.txt"
echo "saved to $out"
