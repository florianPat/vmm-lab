#!/bin/bash
# Usage: source krtest-env.sh; hang-load.sh <loads> <seconds> <logdir>
# loads: any of a b c d (e.g. "abcd"). Synthetic load on the docker socket / port forwards / usernet NAT:
#  a  parallel docker exec + attached docker run streams with 2 GiB stdout each
#  b  many short TCP connections from the Mac to a published nginx port (Lima ssh -L forward)
#  c  container downloads from a Mac HTTP server on 28090 (host.lima.internal), one internet download, DNS bursts
#  d  docker build --no-cache with apk/pecl downloads, in a loop
#  e  guest CPU saturation (one busy loop per vCPU, like a coverage test run)
# Needs: containers set up by "hang-load.sh setup", a python http.server on 127.0.0.1:28090 serving big.
set -u
loads=$1 secs=${2:-300} log=${3:-$OUT/run}
here=$(cd "$(dirname "$0")" && pwd)
if [[ $loads == setup ]]; then
  docker rm -f ld-out ld-web >/dev/null 2>&1
  docker run -d --name ld-out alpine:3.20 sleep infinity >/dev/null
  docker run -d --name ld-web -p 127.0.0.1:28080:80 nginx:alpine >/dev/null
  exit
fi
mkdir -p "$log"
end=$((SECONDS + secs))
pids=()
loop() { while ((SECONDS < end)); do "$@"; done; }
stamp() { echo "$(date +%T) $*"; }

if [[ $loads == *a* ]]; then
  for i in 1 2 3 4; do
    loop bash -c 'n=$(docker exec ld-out sh -c "yes | head -c 2147483648" | wc -c); echo "$(date +%T) exec rc=$? bytes=$n"' >>"$log/a-exec$i.log" 2>&1 &
    pids+=($!)
  done
  for i in 1 2; do
    loop bash -c 'n=$(docker run --rm --log-driver none alpine:3.20 sh -c "yes | head -c 2147483648" | wc -c); echo "$(date +%T) run rc=$? bytes=$n"' >>"$log/a-run$i.log" 2>&1 &
    pids+=($!)
  done
fi
if [[ $loads == *b* ]]; then
  loop bash -c 'ab -q -n 20000 -c 100 -s 10 http://127.0.0.1:28080/ 2>&1 | grep -E "^(Complete|Failed|Requests per|Time taken)"; echo "$(date +%T) ab rc=$?"' >>"$log/b-ab.log" 2>&1 &
  pids+=($!)
fi
if [[ $loads == *c* ]]; then
  docker rm -f ld-net >/dev/null 2>&1
  # shortcut: runs a fixed time inside the container; the host loop only waits for it.
  docker run -d --name ld-net --entrypoint sh curlimages/curl -c "
    end=\$((\$(date +%s) + $secs))
    dl() { while [ \$(date +%s) -lt \$end ]; do curl -s -o /dev/null -m 120 -w \"\$(date +%T) \$1 %{http_code} %{speed_download}\n\" \$1; done; }
    for i in 1 2 3 4; do dl http://host.lima.internal:28090/big & done
    dl 'https://speed.cloudflare.com/__down?bytes=100000000' &
    while [ \$(date +%s) -lt \$end ]; do
      r=\$(seq 1 200 | xargs -P 50 -I{} sh -c 'nslookup -timeout=5 r{}\$\$.example.org >/dev/null 2>&1; nslookup -timeout=5 www.wikipedia.org >/dev/null 2>&1 && echo ok || echo fail')
      echo \"\$(date +%T) dns ok=\$(echo \"\$r\" | grep -c ok) fail=\$(echo \"\$r\" | grep -c fail)\"
      sleep 2
    done
    wait" >/dev/null
  (docker wait ld-net >/dev/null; docker logs ld-net >"$log/c-net.log" 2>&1) &
  pids+=($!)
fi
if [[ $loads == *e* ]]; then
  docker rm -f ld-cpu >/dev/null 2>&1
  docker run -d --name ld-cpu alpine:3.20 sh -c "for i in \$(seq \$(nproc)); do yes >/dev/null & done; sleep $secs; kill 0" >/dev/null
fi
if [[ $loads == *d* ]]; then
  loop bash -c "t0=\$SECONDS; docker build --no-cache --progress=plain -t ld-build '$here/hang-build' >>'$log/d-build-out.log' 2>&1; echo \"\$(date +%T) build rc=\$? \$((SECONDS - t0))s\"" >>"$log/d-build.log" 2>&1 &
  pids+=($!)
fi
stamp "started loads=$loads secs=$secs pids=${pids[*]}" | tee -a "$log/main.log"
wait "${pids[@]}"
stamp "done" | tee -a "$log/main.log"
