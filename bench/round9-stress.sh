#!/usr/bin/env bash
# Usage: round9-stress.sh <label>  -- parallel load on the krun bind mount to shake out queue races: 8 containers
# grep the corpus in parallel while 4 containers write, rename, read back and delete files and 2 run the lat loop.
# Checks: every writer's read-back, the files the host sees afterwards (count and content), grep hits equal to the
# host's, and virtio/fuse messages in the guest kernel log. Prints label,check,value.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
. "$here/round9-lib.sh"
label=$1 ctx=colima-krun dir=$lab/inotify-test/r9stress n=3000
d() { docker --context "$ctx" "$@"; }
rm -rf "$dir"; mkdir -p "$dir/grep"
colima ssh -p krun -- sudo dmesg -C
pids=()
for j in 1 2 3 4; do
  d run --rm -v "$dir:/w" vmm-bench sh -c "bad=0; for i in \$(seq $n); do echo w$j-\$i-\$(head -c 300 /dev/urandom | md5sum | cut -c1-8) > /w/f$j-\$i.tmp; mv /w/f$j-\$i.tmp /w/f$j-\$i; grep -q ^w$j-\$i- /w/f$j-\$i || bad=\$((bad+1)); [ \$((i % 3)) = 0 ] && rm /w/f$j-\$i; done; echo \$bad > /w/bad$j" &
  pids+=($!)
done
for j in $(seq 8); do
  d run --rm -v "$lab/corpus/cms:/src:ro" -v "$dir:/w" vmm-bench sh -c "find /src/vendor -name '*.php' | awk 'NR % 8 == $j - 1' | xargs grep -l namespace | sort > /w/grep/$j" &
  pids+=($!)
done
for j in 1 2; do
  colima ssh -p krun -- "$lab/tools/lat-linux-arm64" "$lab/lat" 20000 >/dev/null &
  pids+=($!)
done
fails=0; for p in "${pids[@]}"; do wait "$p" || fails=$((fails + 1)); done
echo "$label,failed_jobs,$fails"
echo "$label,readback_bad,$(cat "$dir"/bad? | paste -sd+ - | bc)"
echo "$label,host_files,$(ls "$dir" | grep -c '^f[0-9]*-[0-9]*$') (expected $((4 * (n - n / 3))))"
echo "$label,host_content_bad,$(for f in "$dir"/f*-*; do b=${f##*/f}; grep -q "^w$b-" "$f" || echo x; done | wc -l | tr -d ' ')"
host=$(cd "$lab/corpus/cms" && find vendor -name '*.php' -print0 | xargs -0 grep -l namespace | wc -l | tr -d ' ')
echo "$label,grep_hits,$(cat "$dir"/grep/* | wc -l | tr -d ' ') (host $host)"
echo "$label,dmesg_virtio_fuse,$(colima ssh -p krun -- sudo dmesg | grep -ciE 'virtio|fuse|hung|stall|bug')"
rm -rf "$dir"
