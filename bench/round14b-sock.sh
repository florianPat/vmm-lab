#!/usr/bin/env bash
# Usage: round14b-sock.sh krun|vmm <label>  -- Docker API socket path: 1000 GET /_ping on fresh unix connections
# (p50/p90 ms), 100 docker version, 100 docker ps, 50 docker exec (ms per call), 200 sequential docker ps (failures),
# 10 lando php -v when LANDO=1 (lando app started by the caller). Results: results/round14b/sock.csv.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
. "$here/round14b-lib.sh"
e=$1 l=$2
CSV=sock.csv
[[ $e == krun ]] && S=~/.colima/krun/docker.sock || S=~/.docker/run/docker.sock
D() { edocker "$e" "$@"; }
per_call() { # name count cmd...: ms per call
  local n=$2 s; s=$(mono)
  for _ in $(seq "$n"); do "${@:3}" >/dev/null 2>&1; done
  row "$e $l $1 $(python3 -c "print('%.1f' % (($(mono) - $s) / $n * 1000))") ms"
}
python3 - "$S" <<'EOF' | while read -r k v u; do row "$e $l $k $v ${u:-ms}"; done
import socket, sys, time, statistics
v, noeof, timeouts = [], 0, 0
for _ in range(1000):
    t = time.perf_counter()
    s = socket.socket(socket.AF_UNIX); s.settimeout(5); s.connect(sys.argv[1])
    s.sendall(b"GET /_ping HTTP/1.1\r\nHost: d\r\nConnection: close\r\n\r\n")
    b = b""
    try:
        while not b.endswith(b"\r\n\r\nOK"):
            c = s.recv(4096)
            if not c: break
            b += c
    except socket.timeout:
        timeouts += 1
    v.append((time.perf_counter() - t) * 1000)
    # the daemon closes after the reply; count connections whose EOF does not reach the client within 1 s
    s.settimeout(1)
    try:
        s.recv(1)
    except socket.timeout:
        noeof += 1
    s.close()
q = statistics.quantiles(v, n=10)
print("ping_p50 %.3f\nping_p90 %.3f\nping_timeouts %d count\nping_no_eof_1s %d count" % (statistics.median(v), q[8], timeouts, noeof))
EOF
per_call version 100 D version
per_call ps 100 D ps
D run -d --name r14bx alpine:3 sleep 600 >/dev/null
per_call exec 50 D exec r14bx true
D rm -f r14bx >/dev/null
fail=0
for _ in $(seq 200); do D ps >/dev/null 2>&1 || fail=$((fail + 1)); done
row "$e $l ps200_failures $fail count"
if [[ ${LANDO:-} == 1 ]]; then per_call lando_php_v 10 lando_e "$e" php -v; fi
