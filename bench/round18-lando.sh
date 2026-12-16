#!/usr/bin/env bash
# Usage: VZ_COLIMA_HOME=<dir> round18-lando.sh <engine>  -- only the Lando part of round14-p.sh (lando-bench.sh x3) on a
# fresh VM; used for krun in round 18, whose Lando step in the P block had failed (missing Lando build lock).
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
. "$here/app.sh"
. "$here/round18-lib.sh"
e=$1 ctx=$(ctx_of "$1")
power_check "lando-only $e start" || exit 4
eng_up "$e" lando-only
lando_e "$e" start >>"$r14/lando-start-$e.log" 2>&1; lando_check "lando start $e"
for i in 1 2 3; do
  LANDO_NORMAL_PROXY=1 LANDO_PROXY_BACKUP="$r14/backup/lando-proxy" "$here/lando-bench.sh" "$ctx" "$e-lando-$i" | tee -a "$r14/lando.csv"
  lando_check "lando-bench $e $i"
done
power_check "lando-only $e done"
