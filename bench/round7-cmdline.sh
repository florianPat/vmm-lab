#!/usr/bin/env bash
# Usage: round7-cmdline.sh <label> "<extra kernel parameters>"|restore
# Sets GRUB_CMDLINE_LINUX in the krun guest's /etc/default/grub (original kept as /etc/default/grub.r7orig),
# reboots krun with the recommended config, verifies /proc/cmdline and runs the syscall/stat measurements.
# "restore" puts the original file back, reboots and compares /proc/cmdline with results/round7/cmdline-orig.txt.
# 50-cloudimg-settings.cfg overrides GRUB_CMDLINE_LINUX_DEFAULT, so the parameters go into GRUB_CMDLINE_LINUX.
set -uo pipefail
. "$(dirname "$0")/app.sh"
here=$(cd "$(dirname "$0")" && pwd)
. "$here/round7-lib.sh"
label=$1 params=$2
g() { colima ssh -p krun -- sudo sh -c "$1"; }
power_gate "cmdline $label"
g 'test -e /etc/default/grub.r7orig || cp -p /etc/default/grub /etc/default/grub.r7orig'
if [[ $params == restore ]]; then
  g 'cp -p /etc/default/grub.r7orig /etc/default/grub && rm /etc/default/grub.r7orig && update-grub 2>&1 | tail -1'
else
  g "sed 's/^GRUB_CMDLINE_LINUX=.*/GRUB_CMDLINE_LINUX=\"$params\"/' /etc/default/grub.r7orig > /etc/default/grub && update-grub 2>&1 | tail -1"
fi
krun_rec
cmd=$(colima ssh -p krun -- cat /proc/cmdline)
echo "# $label /proc/cmdline: $cmd" | tee -a "$r7/cmdline.log"
if [[ $params == restore ]]; then
  [[ $cmd == "$(cat "$r7/cmdline-orig.txt")" ]] && echo "# restored, identical to cmdline-orig.txt" | tee -a "$r7/cmdline.log" || { echo "MISMATCH after restore" | tee -a "$r7/cmdline.log"; exit 1; }
  exit 0
fi
for p in $params; do [[ " $cmd " == *" $p "* ]] || { echo "parameter $p missing" | tee -a "$r7/cmdline.log"; exit 1; }; done
echo "# $label vulnerabilities: $(g 'grep -H . /sys/devices/system/cpu/vulnerabilities/spectre_v2 /sys/devices/system/cpu/vulnerabilities/spec_store_bypass | sed "s|.*/||"' | tr '\n' ' ') lsm: $(g 'cat /sys/kernel/security/lsm')" | tee -a "$r7/cmdline.log"
d() { docker --context colima-krun "$@"; }
d start $(d ps -aq --filter name="$APP") >/dev/null
echo "# $label apparmor profile of php container: $(d inspect "$APP-php-1" --format '{{.AppArmorProfile}}')" | tee -a "$r7/cmdline.log"
sleep 3
x() { d exec "$APP-php-1" php -n -r "\$s=microtime(true); $1 printf('%.3f', microtime(true)-\$s);"; }
corpus=$lab/corpus/cms
for i in 1 2 3; do
  echo "$label,stat_bind_200k,$(x 'for($i=0;$i<200000;$i++){clearstatcache(); stat("/var/www/html/api/composer.json");}')"
  echo "$label,stat_overlay_200k,$(x 'for($i=0;$i<200000;$i++){clearstatcache(); stat("/usr/local/bin/php");}')"
  echo "$label,getpid_2m,$(x 'for($i=0;$i<2000000;$i++){getmypid();}')"
  s=$(python3 -c 'import time; print(time.monotonic())')
  d run --rm -v "$corpus:/src:ro" vmm-bench sh -c 'find /src/vendor -name "*.php" | head -10000 > /tmp/l; for i in 1 2 3; do xargs stat -c %s < /tmp/l >/dev/null; done'
  echo "$label,php_like_stat_10k,$(python3 -c "import time; print('%.2f' % (time.monotonic() - $s))")"
done | tee -a "$r7/cmdline.csv"
"$here/lat.sh" "r7-cmd-$label" >/dev/null
d run --rm -v "$lab/lat:/lat" -v "$lab/tools:/t:ro" vmm-bench /t/lat-linux-arm64 /lat 20000 >"$r7/lat-ctr-$label.txt"
mv "$lab/results/lat-r7-cmd-$label.txt" "$r7/lat-guest-$label.txt"
grep -E 'getpid|stat_cached|getattr' "$r7/lat-guest-$label.txt" | sed 's/^/guest /'
grep -E 'getpid|stat_cached|getattr' "$r7/lat-ctr-$label.txt" | sed 's/^/ctr   /'
