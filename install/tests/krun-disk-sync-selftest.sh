#!/bin/bash
# Self-test of krun-disk-sync and of what the krunkit wrapper makes of it, with a fake krunkit-bin (no VM).
set -euo pipefail
h=$(mktemp -d); trap 'rm -rf "$h"' EXIT
files=$(cd "$(dirname "$0")/../files" && pwd)
mkdir -p "$h/bin" "$h/libexec" "$h/home/krun" "$h/home/my-app"
cp "$files/krun-disk-sync" "$h/bin/"
cp "$files/krunkit" "$h/libexec/"
printf '#!/bin/bash\necho "${KRUN_BLK_LAZY_SYNC_MS:-wait}"\n' >"$h/libexec/krunkit-bin"
chmod +x "$h/libexec/krunkit-bin"
fails=0
check() { if [[ $2 == "$3" ]]; then echo "ok    $1"; else echo "FAIL  $1: '$2', expected '$3'"; fails=1; fi; }
vm() { "$h/libexec/krunkit" --restful-uri "unix://$h/home/_lima/colima-$1/krunkit-restful.sock"; }

check "off by default" "$("$h/bin/krun-disk-sync" status)" off
check "the VM does not wait by default" "$(vm krun)" 1000
"$h/bin/krun-disk-sync" on -p my-app >/dev/null
check "on is kept" "$("$h/bin/krun-disk-sync" status -p my-app)" on
check "on: the VM waits" "$(vm my-app)" wait
check "another profile is not changed" "$(vm krun)" 1000
"$h/bin/krun-disk-sync" off -p my-app >/dev/null
check "off again" "$(vm my-app)" 1000
rc=0; "$h/bin/krun-disk-sync" on -p missing 2>/dev/null || rc=$?
check "unknown profile refused" "$rc" 1
exit $fails
