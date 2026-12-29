#!/usr/bin/env bash
# Usage: round31-daily.sh http|idle|start <runs>   what a developer notices besides file access, krun (~/.krtest, profile
# ktest) vs OrbStack. http: Mac -> published port. idle: CPU % and phys_footprint of all processes of the engine, one
# idle container. start: stop, then start until `docker run` has worked. CSV: engine,run,test,value
set -uo pipefail
lab=$(cd "$(dirname "$0")/.." && pwd); out=${OUT:-$lab/results/round31}; mkdir -p "$out"; f=$out/daily.csv
[[ -s $f ]] || echo "engine,run,test,value" >"$f"
kc=$HOME/.krtest/bin/krun-colima
ctx() { [[ $1 == krun ]] && echo colima-ktest || echo orbstack; }
pids() { if [[ $1 == krun ]]; then pgrep -f "$HOME/.krtest/"; else pgrep -f '/Applications/OrbStack.app/'; fi; }
cpu() { ps -o cputime= -p "$(pids "$1" | paste -sd, -)" | awk '{ n = split($1, a, ":"); s = 0; for (i = 1; i <= n; i++) s = s * 60 + a[i]; t += s } END { printf "%.2f", t }'; }
mem() { for p in $(pids "$1"); do footprint -p "$p" --noCategories 2>/dev/null | awk '/phys_footprint:/ { v = $2; if ($3 == "GB") v *= 1024; if ($3 == "KB") v /= 1024; print v; exit }'; done | awk '{ s += $1 } END { printf "%.0f", s }'; }
engines() { (($1 % 2)) && echo krun orbstack || echo orbstack krun; }
case $1 in
  http)
    for e in krun orbstack; do docker --context "$(ctx $e)" rm -f r31web >/dev/null 2>&1; done
    docker --context colima-ktest run -d --name r31web -p 127.0.0.1:18181:80 nginx:alpine >/dev/null
    docker --context orbstack run -d --name r31web -p 127.0.0.1:18182:80 nginx:alpine >/dev/null; sleep 3
    for e in krun orbstack; do docker --context "$(ctx $e)" exec r31web sh -c 'dd if=/dev/zero of=/usr/share/nginx/html/big bs=1M count=1024 2>/dev/null'; done
    for n in $(seq "$2"); do for e in $(engines "$n"); do
      [[ $e == krun ]] && u=http://127.0.0.1:18181 || u=http://127.0.0.1:18182
      echo "$e,$n,http_new_connection_p50_ms,$(for _ in $(seq 100); do curl -s -o /dev/null -w '%{time_total}\n' "$u/"; done | sort -n | awk '{ a[NR] = $1 } END { printf "%.2f", a[50] * 1000 }')"
      echo "$e,$n,http_parallel16_req_s,$(ab -q -k -n 20000 -c 16 "$u/" 2>/dev/null | awk '/Requests per second/ { print $4 }')"
      echo "$e,$n,download_mb_s,$(curl -s -o /dev/null -w '%{speed_download}' "$u/big" | awk '{ printf "%.0f", $1 / 1e6 }')"
    done; done
    for e in krun orbstack; do docker --context "$(ctx $e)" rm -f r31web >/dev/null; done ;;
  idle)
    for e in krun orbstack; do docker --context "$(ctx $e)" run -d --name r31idle alpine:3 sleep 100000 >/dev/null; done; sleep 60
    for n in $(seq "$2"); do
      a=$(cpu krun) b=$(cpu orbstack) t=$SECONDS; sleep 60; t=$((SECONDS - t))
      echo "krun,$n,idle_cpu_percent,$(awk "BEGIN { printf \"%.2f\", ($(cpu krun) - $a) * 100 / $t }")"
      echo "orbstack,$n,idle_cpu_percent,$(awk "BEGIN { printf \"%.2f\", ($(cpu orbstack) - $b) * 100 / $t }")"
      for e in krun orbstack; do echo "$e,$n,phys_footprint_mb,$(mem $e)"; done
    done
    for e in krun orbstack; do docker --context "$(ctx $e)" rm -f r31idle >/dev/null; done ;;
  start)
    now() { perl -MTime::HiRes=time -e 'printf "%.2f", time'; }
    for n in $(seq "$2"); do for e in $(engines "$n"); do
      if [[ $e == krun ]]; then "$kc" stop -p ktest >/dev/null 2>&1; else orbctl stop >/dev/null 2>&1; fi
      sleep 3; s=$(now)
      if [[ $e == krun ]]; then "$kc" start -p ktest >/dev/null 2>&1; else orbctl start >/dev/null 2>&1; fi
      for _ in $(seq 300); do docker --context "$(ctx $e)" run --rm alpine:3 true >/dev/null 2>&1 && break; sleep 0.1; done
      echo "$e,$n,start_to_docker_run_s,$(awk "BEGIN { printf \"%.2f\", $(now) - $s }")"
    done; done ;;
esac | tee -a "$f"
