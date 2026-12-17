#!/usr/bin/env bash
# Usage: round23-all.sh  -- the round 23 order: E-core write runs alternating vmm/krun (each engine freshly started on
# every switch, never both up), one P-core run per engine, then memory per engine. An invalid run is repeated (up to
# 3 tries); below 15 % battery the script stops.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
. "$here/round23-lib.sh"
. "$here/app.sh"
cur=none
use() { [[ $cur == "$1" ]] && return; all_down; eng_up "$1" r23; cur=$1
  echo "# $(date '+%T') $1 up; com.docker processes: $(pgrep -f com.docker | wc -l | tr -d ' '), krunkit: $(krun_pid)" >>"$r14/engine.log"
  edocker "$1" image inspect vmm-bench >/dev/null 2>&1 || { echo vmm-bench >>"$r14/raw/created-images-$1.txt"
    printf 'FROM alpine:3.22\nRUN apk add --no-cache fio ripgrep coreutils findutils tar\n' | edocker "$1" build -q -t vmm-bench - >/dev/null; }
  edocker "$1" image inspect "$PHP_IMAGE" >/dev/null 2>&1 || { echo "# $1 lacks the PHP image" | tee -a "$r14/engine.log"; exit 2; }; }
run() { # engine label mode
  local a rc
  use "$1"
  for a in 1 2 3; do
    echo "### $(date '+%F %T') $2 try $a"
    "$here/round23-ecore.sh" "$1" "$2" "$3"; rc=$?
    (( rc == 0 )) && return 0
    (( rc == 4 )) && { echo "### battery below 15 %, stop"; exit 4; }
    echo "### $2 try $a invalid"
  done
}
for spec in vmm:1 krun:1 krun:2 vmm:2 vmm:3 vmm:p krun:3 krun:p; do
  e=${spec%:*} n=${spec#*:}
  if [[ $n == p ]]; then run "$e" "$e-p" p; else run "$e" "$e-bg-$n" bg; fi
done
for e in vmm krun; do
  echo "### $(date '+%F %T') mem $e"
  "$here/round23-mem.sh" "$e" || { (( $? == 4 )) && exit 4; "$here/round23-mem.sh" "$e"; }
done
echo "### $(date '+%F %T') done"
