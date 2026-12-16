#!/bin/bash
# Self-test of the krunkit wrapper's disk lock with a fake krunkit-bin (no VM). Takes about 12 s.
set -euo pipefail
h=$(mktemp -d); trap 'kill $(jobs -p) 2>/dev/null || true; rm -rf "$h"' EXIT
mkdir -p "$h/bin" "$h/libexec"
cp "$(dirname "$0")/../files/krunkit" "$h/bin/krunkit"
printf '#!/bin/bash\necho $$ >>"%s/ran"\nexec sleep "${SLEEP:-30}"\n' "$h" >"$h/libexec/krunkit-bin"
chmod +x "$h/libexec/krunkit-bin"
touch "$h/disk1" "$h/disk2" "$h/cidata.iso" # one ISO for all: the read-only ISO is not locked
k() { exec "$h/bin/krunkit" --cpus 1 --device "virtio-blk,path=$h/$1,format=raw" --device "virtio-blk,path=$h/cidata.iso"; }
fails=0
check() { if [[ $2 == "$3" ]]; then echo "ok    $1"; else echo "FAIL  $1: '$2', expected '$3'"; fails=1; fi; }
ran() { wc -l <"$h/ran" | tr -d ' '; }
: >"$h/ran"

(k disk1) & a=$!
sleep 1
check "krunkit-bin keeps the wrapper's PID (Lima kills that PID)" "$(cat "$h/ran")" "$a"
rc=0; (SLEEP=0 k disk1) 2>"$h/err" || rc=$?
check "second krunkit on the same disk refused" "$rc" 75
check "refused krunkit did not start krunkit-bin" "$(ran)" 1
check "refusal names the disk" "$(cat "$h/err")" "krunkit: $h/disk1 is in use by another krunkit"
rc=0; (SLEEP=0 k disk2) || rc=$?
check "krunkit on another disk starts" "$rc/$(ran)" 0/2
(SLEEP=0 k disk1) & b=$!
sleep 1
kill -KILL "$a"
rc=0; wait "$b" || rc=$?
check "waiting krunkit starts once the old one is killed" "$rc/$(ran)" 0/3
exit $fails
