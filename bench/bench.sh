#!/usr/bin/env bash
# Usage: bench.sh <docker-context> [runs]
# Prints one CSV line per measurement: context,test,run,seconds
set -euo pipefail

ctx=$1
runs=${2:-3}
lab=$(cd "$(dirname "$0")/.." && pwd)
corpus=$lab/corpus/cms
scratch=$lab/scratch-$ctx
d() { docker --context "$ctx" "$@"; }

d build -q -t vmm-bench - >/dev/null <<'EOF'
FROM alpine:3.22
RUN apk add --no-cache fio ripgrep coreutils findutils tar
EOF

drop_guest_caches() { d run --rm --privileged --pid=host vmm-bench sh -c 'sync; echo 3 > /proc/sys/vm/drop_caches'; }

measure() {
  local name=$1 run=$2; shift 2
  local start end
  start=$(python3 -c 'import time; print(time.monotonic())')
  "$@" >/dev/null 2>&1
  end=$(python3 -c 'import time; print(time.monotonic())')
  python3 -c "print('$ctx,$name,$run,%.3f' % ($end - $start))"
}

in_box() { d run --rm -v "$corpus:/src:ro" -v "$scratch:/out" vmm-bench sh -c "$1"; }

rm -rf "$scratch" && mkdir -p "$scratch"

for run in $(seq 1 "$runs"); do
  measure container_start_x10 "$run" sh -c "for i in 1 2 3 4 5 6 7 8 9 10; do docker --context $ctx run --rm vmm-bench true; done"

  drop_guest_caches
  measure find_stat_cold "$run" in_box 'find /src -type f -printf "%s\n" | wc -l'
  measure find_stat_warm "$run" in_box 'find /src -type f -printf "%s\n" | wc -l'

  drop_guest_caches
  measure grep_php_cold "$run" in_box 'rg -c --no-ignore -t php "namespace" /src | wc -l'
  measure grep_php_warm "$run" in_box 'rg -c --no-ignore -t php "namespace" /src | wc -l'

  measure write_small_files "$run" in_box 'cd /src && tar cf - vendor/symfony | tar xf - -C /out && sync'
  measure delete_small_files "$run" in_box 'rm -rf /out/vendor && sync'

  measure fio_bind_randrw "$run" in_box 'fio --name=b --directory=/out --size=256m --rw=randrw --bs=4k --ioengine=psync --group_reporting && rm -f /out/b.*'
  measure fio_bind_seqread "$run" in_box 'fio --name=s --directory=/out --size=1g --rw=read --bs=1m --ioengine=psync --group_reporting && rm -f /out/s.*'
  measure fio_container_randrw "$run" in_box 'mkdir -p /tmp/f && fio --name=c --directory=/tmp/f --size=256m --rw=randrw --bs=4k --ioengine=psync --group_reporting'
done

rm -rf "$scratch"
