#!/usr/bin/env bash
# Usage: round7-cpu.sh host|<docker-context> <label>
# tools/cpubench.c (clang -O3 on the host, gcc -O3 static musl in the VM) 1 and 11 threads, three runs each;
# in the VM also php_cpu_loop and sysbench cpu (1 and 11 threads). CSV: label,test,value
set -uo pipefail
. "$(dirname "$0")/app.sh"
here=$(cd "$(dirname "$0")" && pwd)
. "$here/round7-lib.sh"
where=$1 label=$2
power_gate "cpu $label"
if [[ $where == host ]]; then
  bin=$lab/tools/cpubench-mac
  [[ -x $bin ]] || clang -O3 -o "$bin" "$lab/tools/cpubench.c"
  run() { "$bin" "$@"; }
else
  d() { docker --context "$where" "$@"; }
  [[ -x $lab/tools/cpubench-linux-arm64 ]] || d run --rm -v "$lab/tools:/t" alpine:3 sh -c \
    'apk add -q gcc musl-dev >/dev/null && gcc -O3 -static -o /t/cpubench-linux-arm64 /t/cpubench.c'
  run() { d run --rm -v "$lab/tools:/t:ro" vmm-bench /t/cpubench-linux-arm64 "$@"; }
fi
for i in 1 2 3; do
  run 1 | sed -E "s/^int_threads=1 seconds=([0-9.]+).*/$label,int_1t_s,\1/; s/^read_GBps=([0-9.]+).*/$label,read_GBps,\1/; s/^chase_ns=([0-9.]+).*/$label,chase_ns,\1/"
  run 11 | sed -E "s/^int_threads=11 seconds=([0-9.]+).*/$label,int_11t_s,\1/"
done
if [[ $where != host ]]; then
  php=$PHP_IMAGE
  for i in 1 2 3; do
    echo "$label,php_cpu_loop_s,$(d run --rm "$php" php -n -r '$s=microtime(true); for($i=0;$i<30000000;$i++){} printf("%.3f", microtime(true)-$s);')"
  done
  d image inspect r7-sysbench >/dev/null 2>&1 || printf 'FROM alpine:3\nRUN apk add --no-cache sysbench\n' | d build -q -t r7-sysbench - >/dev/null
  for t in 1 11; do for i in 1 2 3; do
    echo "$label,sysbench_cpu_${t}t_eps,$(d run --rm r7-sysbench sysbench cpu --threads=$t --time=10 run | awk '/events per second/{print $4}')"
  done; done
fi
