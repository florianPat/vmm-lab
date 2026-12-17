#!/usr/bin/env bash
# Usage: round23-ecore.sh krun|vmm <label> bg|once|p  -- one run of the round 14 E-core write set (the round7-write.sh
# steps on the bind mount, without the host-edit check) on the running engine. bg: before every step
# taskpolicy -b is re-applied to all VM processes and every thread must show priority <= 4; during the step a sampler
# logs threads above 4 every 2 s and re-applies the pin (single threads lifted by the kernel, e.g. priority
# inheritance, cannot be forced back and are only counted). once: the round 14/18 method as a control, pin applied
# and verified once before the first step, the sampler only logs. p: no pin (P-core reference).
# Rows: write.csv label,test,seconds,mode,valid,power,batt; pin.csv label,test,procs,threads,not_bg,tries,samples,
# samples_not_bg,max_not_bg,vm_pid. Exit 1 when the run is invalid (pin not verified before a step, or a sleep), 4
# below 15 % battery.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
. "$here/round23-lib.sh"
. "$here/app.sh"
warm=$(sed -n "s/^warm='\(.*\)'$/\1/p" "$here/round7-write.sh")
e=$1 label=$2 mode=$3
data=$lab/inotify-test/r7data host=$lab/inotify-test/r7w
batt_ok "ecore $label" || exit 4
rm -rf "$host"; mkdir -p "$host"
w0=$(date +%s) valid=1 rows=()
step() { # name image command
  local name=$1 img=$2 cmd=$3 s t log=$r14/raw/sampler-$label-$1.log samples=0 bad=0 max=0
  : >"$log"
  if [[ $mode == bg ]]; then
    pin_verify "$e" || valid=0
    sampler_on "$e" "$log"
  elif [[ $mode == once ]]; then
    if [[ $name == tar_extract_22k ]]; then pin_verify "$e" || valid=0; else PIN="$(pin_count "$e" 2>/dev/null) 0"; fi
    sampler_on "$e" "$log" log
  else
    pin "$e" off 2>/dev/null; PIN="$(pin_count "$e" 2>/dev/null) 0"
  fi
  s=$(mono)
  edocker "$e" run --rm -v "$host:/w" -v "$data:/data:ro" "$img" sh -c "$cmd" >>"$r14/raw/ecore-$e.log" 2>&1
  t=$(python3 -c "print('%.2f' % ($(mono) - $s))")
  if [[ $mode != p ]]; then
    sampler_off
    read -r samples bad max < <(awk '/^[0-9]/ { n++; if ($4 > 0) b++; if ($4 > m) m = $4 } END { print n + 0, b + 0, m + 0 }' "$log")
  fi
  echo "$label,$name,${PIN// /,},$samples,$bad,$max,$(eng_pid "$e")" | tee -a "$r14/pin.csv"
  rows+=("$label,$name,$t,$mode")
}
step tar_extract_22k vmm-bench 'mkdir -p /w/x && tar -xf /data/tree.tar -C /w/x'
step cache_warmup_10k "$PHP_IMAGE" "php -n -r '$warm'"
step cache_rewarm_10k "$PHP_IMAGE" "php -n -r '$warm'"
step npm_extract_33k vmm-bench 'mkdir -p /w/n && tar -xzf /data/npm.tgz -C /w/n'
step rm_rf_all vmm-bench 'rm -rf /w/x /w/cache /w/n'
[[ $mode != p ]] && pin "$e" off 2>/dev/null
slept_since "$w0" && { valid=0; echo "# sleep during $label" | tee -a "$r14/power.log"; }
for r in "${rows[@]}"; do echo "$r,$valid,$(power_src),$(batt_pct)" | tee -a "$r14/write.csv"; done
rm -rf "$host"
(( valid ))
