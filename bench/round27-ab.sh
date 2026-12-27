#!/usr/bin/env bash
# Usage: round27-ab.sh <bundle-A> <bundle-B> <order...>   e.g. round27-ab.sh install/dist/krun-lab-20261223 install/dist/krun-lab-20261226 A B B A A B
# libkrun lab/round26 (A) against lab/round27 (B: upstream virtio-fs backports: one host file for read-only handles,
# atomic append, xattr fixes) on a throw-away profile "ktest" installed from <bundle-A>; B only swaps in the libkrun
# of <bundle-B>. The daily VM (profile krun in ~/.krun-lab) is stopped, ~/.krun-lab moved aside and both restored at
# the end, running containers started again. Waits up to 3 h for AC power and 5 idle minutes at the start; before every boot stops when
# on battery (unless R27_BATTERY=1 and above 30 %), the owner is active or in daytime. Per boot: bench-fs.sh, round20-write.sh bind, round20-notify.sh, and
# open/append tests on the bind mount. CSV cfg,run,test,value -> results/round27/ab.csv.
set -uo pipefail
lab=$(cd "$(dirname "$0")/.." && pwd)
bundle=$(cd "$1" && pwd) libB=$(cd "$2" && pwd)/payload/lib/libkrun.1.dylib
shift 2
out=$lab/results/round27
mkdir -p "$out/raw"
prefix=$HOME/.krun-lab kc=$HOME/.krun-lab/bin/krun-colima
export CTX=colima-ktest
corpus=$lab/corpus/cms wdir=$lab/inotify-test/r27
mono() { python3 -c 'import time; print(time.monotonic())'; }
idle_s() { ioreg -c IOHIDSystem | awk '/HIDIdleTime/ {print int($NF/1000000000); exit}'; }
batt() { pmset -g batt | grep -o '[0-9]*%' | tr -d %; }
# R27_BATTERY=1: battery is fine (Apple Silicon without Low Power Mode runs at full speed) while above 30 %.
on_ac() { pmset -g batt | head -1 | grep -q 'AC Power' || { [[ ${R27_BATTERY:-} == 1 ]] && (($(batt) > 30)) && [[ $(pmset -g | awk '$1 == "lowpowermode" { print $2 }') != 1 ]]; }; }
log() { echo "# $(date '+%F %T') $*" | tee -a "$out/raw/run.log" >&2; }
kpid() { pgrep -f "$prefix/home/_lima/colima-ktest/krunkit-restful.sock" | head -1; }
d() { docker --context "$CTX" "$@"; }
quiet() {
  local why=
  on_ac || why=battery
  (($(idle_s) < 120)) && why+=" owner active"
  ((10#$(date +%H%M) >= 900 && 10#$(date +%H%M) < 1800)) && why+=" daytime"
  log "$1: idle $(idle_s) s, battery $(batt) %, load $(sysctl -n vm.loadavg)${why:+, STOP:$why}"
  [[ -z $why ]]
}
[[ -s $out/ab.csv ]] || echo "cfg,run,test,value" >"$out/ab.csv"

for ((i = 0; i < 180; i++)); do on_ac && (($(idle_s) >= 300)) && break; ((i == 0)) && log "waiting for AC power and 5 idle minutes"; sleep 60; done
on_ac && (($(idle_s) >= 300)) || { log "no AC power or owner active after 3 h, nothing changed"; exit 3; }
for ((i = 0; i < 60; i++)); do [[ $(sysctl -n vm.loadavg | awk '{print ($2 < 2)}') == 1 ]] && break; sleep 60; done

running=$(docker --context colima-krun ps -q 2>/dev/null)
log "daily VM: stopping, $(wc -w <<<"$running") running containers"
"$prefix/bin/krun-colima" stop -p krun >/dev/null 2>&1
bak=$HOME/.krun-lab.before-round27
[[ -e $bak ]] && { log "error: $bak exists"; exit 1; }
mv "$prefix" "$bak"
restore() {
  "$bundle/uninstall.sh" --profile ktest --yes >"$out/raw/uninstall.log" 2>&1
  log "uninstall rc=$?"
  rm -rf "$prefix" "$wdir"
  mv "$bak" "$prefix"
  "$prefix/bin/krun-colima" start -p krun >"$out/raw/daily-start.log" 2>&1
  log "daily VM start rc=$? lib $(lsof -p "$(pgrep -f "$prefix/home/_lima/colima-krun/krunkit-restful.sock" | head -1)" -Fn | grep -c 'krun-lab/lib/libkrun')"
  [[ -n $running ]] && docker --context colima-krun start $running >/dev/null 2>&1
  log "daily containers running: $(docker --context colima-krun ps -q | wc -l | tr -d ' ')"
}
trap restore EXIT

"$bundle/install.sh" --profile ktest --cpus 11 --memory 8 --disk 30 --no-activate --no-autostart >"$out/raw/install.log" 2>&1
rc=$?; log "install rc=$rc"; grep -E '^(ok|FAIL) ' "$out/raw/install.log" >&2
((rc == 0)) || exit 1
libA=$prefix/lib/libkrun.1.dylib.round26
cp "$prefix/lib/libkrun.1.dylib" "$libA"
printf 'FROM alpine:3.22\nRUN apk add --no-cache fio ripgrep coreutils findutils tar\n' | d build -q -t vmm-bench - >/dev/null

t() { # cfg run name command (in a container with the corpus at /src and a writable bind mount at /w)
  local s e
  s=$(mono)
  d run --rm -v "$corpus:/src:ro" -v "$wdir:/w" vmm-bench sh -c "$4" >"$out/raw/$1-$2-$3.out" 2>&1
  e=$(mono)
  echo "$1,$2,$3,$(python3 -c "print('%.2f' % ($e - $s))")" >>"$out/ab.csv"
}

run() { # cfg run
  local c=$1 r=$2 lib
  [[ $c == A ]] && lib=$libA || lib=$libB
  cp "$lib" "$prefix/lib/libkrun.1.dylib.new" && mv "$prefix/lib/libkrun.1.dylib.new" "$prefix/lib/libkrun.1.dylib"
  "$kc" stop -p ktest >/dev/null 2>&1
  "$kc" start -p ktest >/dev/null 2>&1 || { log "$c $r: start failed"; return 1; }
  log "$c $r: lib $(shasum -a 256 "$prefix/lib/libkrun.1.dylib" | cut -c1-8) loaded $(lsof -p "$(kpid)" -Fn | grep -c 'n.*krun-lab/lib/libkrun')"
  sleep 30
  bash "$lab/bench/bench-fs.sh" "$CTX" "$c-$r" | sed "s/^$c-$r,/$c,$r,/" >>"$out/ab.csv"
  bash "$lab/bench/round20-write.sh" bind "$c-$r" | sed "s/^$c-$r,/$c,$r,/" >>"$out/ab.csv"
  bash "$lab/bench/round20-notify.sh" "$c-$r" | sed "s/^$c-$r,/$c,$r,/" >>"$out/ab.csv"
  rm -rf "$wdir"; mkdir -p "$wdir"
  t "$c" "$r" open_10k_php_3x_p8 'find /src/vendor -name "*.php" | head -10000 > /tmp/l; for i in 1 2 3; do xargs -P8 -n200 cat < /tmp/l >/dev/null; done'
  t "$c" "$r" open_one_file_64x200 'for j in $(seq 64); do (for i in $(seq 200); do cat /src/composer.json >/dev/null; done) & done; wait'
  echo "$c,$r,krunkit_fds_after_open,$(lsof -p "$(kpid)" 2>/dev/null | wc -l | tr -d ' ')" >>"$out/ab.csv"
  t "$c" "$r" append_4x5000_lines 'for w in 1 2 3 4; do (for i in $(seq 5000); do echo "$w $i" >> /w/log; done) & done; wait'
  echo "$c,$r,append_lines_ok,$(grep -cE '^[1-4] [0-9]+$' "$wdir/log")" >>"$out/ab.csv"
  t "$c" "$r" append_dd_256m 'dd if=/dev/zero of=/w/big bs=64k count=4096 oflag=append conv=notrunc 2>/dev/null; sync'
  rm -rf "$wdir"
}

n=0
for c in "$@"; do
  n=$((n + 1))
  quiet "$c $n" || exit 3
  for try in 1 2; do run "$c" "$n" && break; done
done
log "done"
