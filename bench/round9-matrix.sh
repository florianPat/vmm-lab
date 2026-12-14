#!/usr/bin/env bash
# Usage: round9-matrix.sh [modes...]  -- for each KRUN_FS_INLINE mode (off = 0, 1 = adaptive, the default since ed9b5370, 2 = always): restart krun
# in the recommended config with that mode, then round9-read.sh and round9-write.sh, normal and bg, 3 runs each.
set -uo pipefail
. "$(dirname "$0")/app.sh"
here=$(cd "$(dirname "$0")" && pwd)
. "$here/round9-lib.sh"
for m in "${@:-off 1 2}"; do
  case $m in off) l=r9-off; v=0 ;; 1) l=r9-ad; v=1 ;; 2) l=r9-all; v=2 ;; esac
  l=$l${SUFFIX:-}
  KRUN_FS_INLINE=$v krun_rec
  docker --context colima-krun start "$APP-database-1" "$APP-redis-1" "$APP-php-1" "$APP-apache-1" >/dev/null
  sleep 10
  MODES="normal bg" "$here/round9-read.sh" krun "$l" 3
  MODES="normal bg" "$here/round9-write.sh" krun "$l" 3
done
echo matrix done
