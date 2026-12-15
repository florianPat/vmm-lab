#!/usr/bin/env bash
# Usage: round14b-net.sh krun|vmm <label> [big|local]  -- network throughput for the running engine, 3 runs each:
# mac_to_ctr (curl of a 1 GiB file from nginx on a published port), ctr_to_mac (2 GiB from a container to a TCP sink
# on the Mac's loopback via host.docker.internal), ctr_internet (1 GiB download, 1 run), pull (one docker pull).
# "local" stops after the two local tests; "big" adds the same two local tests on a docker network with MTU 65520. Results: results/round14b/net.csv (Gbit/s, s).
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
. "$here/round14b-lib.sh"
e=$1 l=$2 big=${3:-}
CSV=net.csv
D() { edocker "$e" "$@"; }
sink=$r14/raw/net-sink-$l.txt
python3 -c 'import socket,time
s=socket.socket(); s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1); s.bind(("127.0.0.1",15201)); s.listen(1)
while True:
    c,_=s.accept(); n=0; t=time.time()
    while (b:=c.recv(1<<20)): n+=len(b)
    print("%.2f" % (n*8/(time.time()-t)/1e9), flush=True); c.close()' >"$sink" &
sink_pid=$!
trap 'kill $sink_pid 2>/dev/null; D rm -f r14bsrv r14bsrvbig >/dev/null 2>&1; D network rm r14bbig >/dev/null 2>&1' EXIT

srv() { # name port [network]
  D run -d --name "$1" ${3:+--network "$3"} -p "$2":80 nginx:1.27-alpine sh -c \
    'head -c 1073741824 /dev/zero > /usr/share/nginx/html/1g; exec nginx -g "daemon off;"' >/dev/null
  for _ in $(seq 60); do curl -sf -o /dev/null -r 0-0 "http://127.0.0.1:$2/1g" && return; sleep 1; done
}
local_tests() { # suffix port [network]
  local i v
  for i in 1 2 3; do
    v=$(curl -s -o /dev/null -w '%{speed_download}' "http://127.0.0.1:$2/1g")
    row "$e $l mac_to_ctr$1 $i $(python3 -c "print('%.2f' % ($v*8/1e9))") Gbit/s"
  done
  for i in 1 2 3; do
    D run --rm ${3:+--network "$3"} python:3-alpine python3 -c 'import socket; s=socket.create_connection(("host.docker.internal",15201)); b=bytes(1<<20); [s.sendall(b) for _ in range(2048)]; s.close()'
    sleep 1
    row "$e $l ctr_to_mac$1 $i $(tail -1 "$sink") Gbit/s"
  done
}

usernet_cpu() { ps -o time= -p "$(pgrep -f 'limactl usernet' | head -1)" 2>/dev/null | tr -d ' '; }
echo "# $(date '+%T') net $e $l: usernet cpu $(usernet_cpu); power $(power_src)" | tee -a "$r14/engine.log"
srv r14bsrv 18090
local_tests "" 18090
[[ $big == local ]] && exit 0
if [[ $big == big ]]; then
  D network create --opt com.docker.network.driver.mtu=65520 r14bbig >/dev/null
  srv r14bsrvbig 18091 r14bbig
  local_tests _mtu65520net 18091 r14bbig
fi
# One run: the link (~0.11 Gbit/s measured on the Mac) is the bottleneck, not the VM.
v=$(D run --rm curlimages/curl -s -o /dev/null -w '%{speed_download}' https://proof.ovh.net/files/1Gb.dat)
row "$e $l ctr_internet 1 $(python3 -c "print('%.3f' % ($v*8/1e9))") Gbit/s"
D image rm -f node:22-bookworm >/dev/null 2>&1
s=$(mono); D pull -q node:22-bookworm >/dev/null
row "$e $l pull_node22 1 $(python3 -c "print('%.1f' % ($(mono) - $s))") s"
D image rm -f node:22-bookworm >/dev/null 2>&1
echo "# $(date '+%T') net $e $l done: usernet cpu $(usernet_cpu)" | tee -a "$r14/engine.log"
