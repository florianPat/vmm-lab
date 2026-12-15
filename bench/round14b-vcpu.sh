#!/usr/bin/env bash
# Usage: round14b-vcpu.sh  -- vCPU layer on krun, measurement only:
# V1 wakeup cost (round14b-wake.sh) with KRUN_HALT_POLL_US=0 and 50; V2 cpu 11/8/5 and V3 THP always vs madvise
# (runtime sysfs) on the read subset (round9-read.sh, 3 runs) and micro.sh (3 runs) in the bench app.
# colima.yaml is restored from results/round14b/backup at the end. Results in results/round14b.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
. "$here/round14b-lib.sh"
yaml=~/.colima/krun/colima.yaml
thp=/sys/kernel/mm/transparent_hugepage/enabled
restore_yaml() { cp -p "$r14/backup/colima.yaml" "$yaml"; }
trap restore_yaml EXIT
subset() { # label
  lando_e krun start >"$r14/raw/lando-start-$1.log" 2>&1; lando_check "lando start $1"
  R9_RESULTS=$r14 MODES=normal "$here/round9-read.sh" krun "$1" 3 >/dev/null 2>"$r14/raw/read-$1.err"
  for _ in 1 2 3; do "$here/micro.sh" colima-krun "$1" >>"$r14/micro.csv" 2>>"$r14/raw/micro-$1.err"; done
}
lando_stop() { lando_e krun stop >>"$r14/raw/lando-start-$1.log" 2>&1; lando_check "lando stop $1"; }

# V1 + V2(11) + V3
krun_up v-cpu11
"$here/round14b-wake.sh" krun wake-poll0
subset vcpu-11
thp0=$(kssh cat $thp | sed 's/.*\[\(.*\)\].*/\1/')
echo "# THP before: $(kssh cat $thp)" | tee -a "$r14/engine.log"
kssh sudo tee $thp <<<always >/dev/null
echo "# THP set: $(kssh cat $thp)" | tee -a "$r14/engine.log"
subset thp-always
kssh sudo tee $thp <<<"$thp0" >/dev/null
echo "# THP after revert: $(kssh cat $thp)" | tee -a "$r14/engine.log"
lando_stop vcpu-11
KRUN_HALT_POLL_US=50 krun_up v-poll50
"$here/round14b-wake.sh" krun wake-poll50
for n in 8 5; do
  sed -i '' "s/^cpu: 11$/cpu: $n/" "$yaml"
  krun_up "v-cpu$n"
  "$here/round14b-wake.sh" krun "wake-cpu$n"
  subset "vcpu-$n"
  lando_stop "vcpu-$n"
  restore_yaml
done
krun_up v-cpu11-end
cmp "$r14/backup/colima.yaml" "$yaml" && echo "# colima.yaml identical to backup" | tee -a "$r14/engine.log"
