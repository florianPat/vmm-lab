#!/usr/bin/env bash
# Usage: round9-profile.sh <profile dylib>  -- worker wakes and inline counts: stages the lab/round9-profile build,
# runs round9-profile-write.sh with KRUN_FS_INLINE off and 1, unpinned and bg, then restages lab/round9 from
# results/round9/backup/libkrun-r9.dylib.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
. "$here/round9-lib.sh"
rm -f "$lab/lib/libkrun.1.dylib"; cp "$1" "$lab/lib/libkrun.1.dylib"
install_name_tool -id /opt/homebrew/opt/libkrun/lib/libkrun.1.dylib "$lab/lib/libkrun.1.dylib"
codesign -f -s - "$lab/lib/libkrun.1.dylib"
for m in off 1; do
  v=$m; [[ $m == off ]] && v=0
  KRUN_FS_PROFILE=1 KRUN_FS_INLINE=$v krun_rec
  "$here/round9-profile-write.sh" "p-$m"
  pin krun on
  "$here/round9-profile-write.sh" "p-$m-bg"
  pin krun off
done
# Overwriting a signed dylib in place gets the next process that maps it killed, so replace and re-sign.
rm -f "$lab/lib/libkrun.1.dylib"; cp "$r9/backup/libkrun-r9.dylib" "$lab/lib/libkrun.1.dylib"
codesign -f -s - "$lab/lib/libkrun.1.dylib"
echo profile done
