#!/usr/bin/env bash
# Usage: round26-mem.sh <bundle-dir> <old-lib> <order...>   e.g. round26-mem.sh install/dist/test-r26 old.dylib A B B A
# Free page reporting in 16 KiB pieces plus the faster trim timer (B) against round 23's setup (A: round 25 lib,
# 2 MiB reports, trim after a 5-minute load average below 0.5), on a throw-away profile "ktest" installed from
# <bundle-dir> (~/.krun-lab is moved aside and restored). Per run: fresh boot, 60 s, the round 23 workload (read set
# and a tar of the corpus), then phys_footprint every minute for 10 min, then a churn test (5 x 2 GB written to a
# tmpfs and deleted, 3 s apart so the freed pages are reported in between). R26_LOAD and R26_IDLE_MIN below.
# Results in results/round26.
set -uo pipefail
lab=$(cd "$(dirname "$0")/.." && pwd)
bundle=$(cd "$1" && pwd) oldlib=$2
shift 2
out=$lab/results/round26
mkdir -p "$out/raw"
prefix=$HOME/.krun-lab kc=$HOME/.krun-lab/bin/krun-colima ctx=colima-ktest
corpus=$lab/corpus/cms
mib() { awk '{print ($2 == "GB") ? int($1 * 1024) : ($2 == "KB") ? int($1 / 1024) : int($1)}'; }
g() { "$kc" ssh -p ktest -- "$@"; }
kpid() { pgrep -f "$prefix/home/_lima/colima-ktest/krunkit-restful.sock" | head -1; }
mono() { python3 -c 'import time; print(time.monotonic())'; }

[[ -s $out/mem.csv ]] || echo "cfg,run,step,time,rss_mib,phys_footprint_mib,guest_used_mib,guest_buff_mib,guest_free_mib" >"$out/mem.csv"
[[ -s $out/churn.csv ]] || echo "cfg,run,churn_s,phys_after_mib" >"$out/churn.csv"
[[ -s $out/workload.csv ]] || echo "cfg,run,test,seconds" >"$out/workload.csv"

snap() { # cfg run step
  local pid f
  pid=$(kpid)
  f=$(footprint -p "$pid" --noCategories 2>/dev/null)
  echo "$1,$2,$3,$(date +%T),$(($(ps -o rss= -p "$pid") / 1024)),$(sed -n 's/.*phys_footprint: \([0-9.]*\) \([KMG]B\).*/\1 \2/p' <<<"$f" | mib),$(g free -m | awk '/^Mem:/ { print $3 "," $6 "," $4 }')" |
    tee -a "$out/mem.csv"
}

old_trim=$(git -C "$lab" show 3424205:install/files/provision.sh | awk '/^put 0755 \/usr\/local\/sbin\/krun-mem-trim/ { f = 1; next } f && /^EOF$/ { exit } f')
old_timer=$(git -C "$lab" show 3424205:install/files/provision.sh | awk '/^if put 0644 \/etc\/systemd\/system\/krun-mem-trim.timer/ { f = 1; next } f && /^EOF$/ { exit } f')
kernel=$(awk '$1 == "kernel" { print $2 }' "$bundle/MANIFEST")

setup() { # A|B: libkrun and guest settings, applied before the reboot of the next run
  if [[ $1 == A ]]; then
    cp "$oldlib" "$prefix/lib/libkrun.1.dylib.new" && mv "$prefix/lib/libkrun.1.dylib.new" "$prefix/lib/libkrun.1.dylib"
    g sudo rm -f /etc/tmpfiles.d/krun-lab-page-reporting.conf
    g sudo tee /usr/local/sbin/krun-mem-trim >/dev/null <<<"$old_trim"
    g sudo tee /etc/systemd/system/krun-mem-trim.timer >/dev/null <<<"$old_timer"
  else
    cp "$bundle/payload/lib/libkrun.1.dylib" "$prefix/lib/libkrun.1.dylib.new" && mv "$prefix/lib/libkrun.1.dylib.new" "$prefix/lib/libkrun.1.dylib"
    g sudo bash "$prefix/guest/provision.sh" "$kernel" >/dev/null 2>&1
  fi
}

run() { # cfg run
  local c=$1 r=$2 s e i
  setup "$c"
  "$kc" stop -p ktest >/dev/null 2>&1
  "$kc" start -p ktest >/dev/null 2>&1 || { echo "start failed" >&2; return 1; }
  echo "# $c $r: lib $(shasum -a 256 "$prefix/lib/libkrun.1.dylib" | cut -c1-8) loaded $(lsof -p "$(kpid)" -Fn | grep -c 'n.*krun-lab/lib/libkrun') order $(g cat /sys/module/page_reporting/parameters/page_reporting_order) timer $(g systemctl show -P TimersMonotonic krun-mem-trim.timer | grep -o 'OnUnitActiveUSec=[^ ;]*')" |
    tee -a "$out/raw/setup.txt"
  sleep 60
  snap "$c" "$r" boot
  bash "$lab/bench/bench-fs.sh" "$ctx" "$c-$r" | sed "s/^$c-$r,/$c,$r,/" >>"$out/workload.csv"
  s=$(mono)
  bytes=$(docker --context "$ctx" run --rm -v "$corpus:/src:ro" vmm-bench sh -c 'tar cf - -C /src . | wc -c')
  e=$(mono)
  echo "$c,$r${R26_LOAD:+-load$R26_LOAD},tar_corpus,$(python3 -c "print('%.2f' % ($e - $s))")" >>"$out/workload.csv"
  [[ ${bytes:-0} -gt 1000000 ]] || { echo "# $c $r: workload did not run (tar bytes ${bytes:-none})" | tee -a "$out/raw/setup.txt"; return 3; }
  # R26_LOAD=<s>: keep 4 vCPUs busy that long after the workload, as a test suite would, before the idle samples.
  ((${R26_LOAD:-0} > 0)) && docker --context "$ctx" run --rm vmm-bench sh -c \
    "for i in 1 2 3 4; do timeout $R26_LOAD sh -c 'while :; do :; done' & done; wait"
  for ((i = 0; i <= ${R26_IDLE_MIN:-10}; i++)); do
    snap "$c" "$r" "idle_${i}min"
    ((i < ${R26_IDLE_MIN:-10})) && sleep $((60 - 5))
  done
  g journalctl -u krun-mem-trim.service --since=-15min -o short-monotonic --no-pager >"$out/raw/trim-$c-$r.txt" 2>&1
  s=$(mono)
  docker --context "$ctx" run --rm --tmpfs /t:size=3g vmm-bench sh -c \
    'for i in 1 2 3 4 5; do dd if=/dev/zero of=/t/x bs=1M count=2000 2>/dev/null; rm /t/x; sleep 3; done'
  e=$(mono)
  sleep 30
  echo "$c,$r,$(python3 -c "print('%.2f' % ($e - $s - 15))"),$(footprint -p "$(kpid)" --noCategories 2>/dev/null | sed -n 's/.*phys_footprint: \([0-9.]*\) \([KMG]B\).*/\1 \2/p' | mib)" |
    tee -a "$out/churn.csv"
}

bak=$HOME/.krun-lab.before-round26
[[ -e $bak ]] && { echo "error: $bak exists" >&2; exit 1; }
mv "$prefix" "$bak"
trap 'rm -rf "$prefix"; mv "$bak" "$prefix"' EXIT
"$bundle/install.sh" --profile ktest --cpus 11 --memory 8 --disk 20 --no-activate --no-autostart >"$out/raw/install.log" 2>&1
echo "install rc=$?"; grep -E '^(ok|FAIL) ' "$out/raw/install.log"
printf 'FROM alpine:3.22\nRUN apk add --no-cache fio ripgrep coreutils findutils tar\n' | docker --context "$ctx" build -q -t vmm-bench - >/dev/null
n=0
for c in "$@"; do
  n=$((n + 1))
  for try in 1 2; do run "$c" "$n" && break; done
done
"$bundle/uninstall.sh" --profile ktest --yes >"$out/raw/uninstall.log" 2>&1; echo "uninstall rc=$?"
