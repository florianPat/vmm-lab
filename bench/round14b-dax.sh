#!/usr/bin/env bash
# Usage: round14b-dax.sh <dylib-dir> [MiB]  -- DAX feasibility on krun with a test libkrun (lab/round14-dax build in
# <dylib-dir>, KRUN_FS_DAX_MB window, default 4096). One fresh boot per mode (MODES, default "always never"), the home
# share remounted with dax=<mode> (never: same window, no mappings). Per mode: correctness.sh, round7-hold.sh notify (mmap + host change/grow/truncate/rename),
# a guest mmap of a 64 MiB file truncated on the host, then reads (3 runs): cold cat of 20k small php files, a 1 GiB
# file cold and warm, bench-fs.sh (find/grep/php_like_stat_10k); krunkit RSS and guest free after the reads.
# Results: results/round14b/dax.csv, dax-*.txt. The installed lib/ is not touched; krun_up at the end restores it.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
. "$here/round14b-lib.sh"
libdir=$1 mb=${2:-4096}
CSV=dax.csv
t=$r14/raw/daxtest
mkdir -p "$t"
cd / || exit 1 # limactl shell enters the host cwd in the guest, which would keep the share busy
corpus=$lab/corpus/cms
mnt=$(cd ~ && pwd)
klog=~/.colima/_lima/colima-krun/krunkit.log

alive() { kill -0 "$(krun_pid)" 2>/dev/null && kssh true 2>/dev/null; }
remount() { # always|never
  local m opts
  m=$(kssh grep " $mnt virtiofs" /proc/mounts | head -1)
  opts=$(echo "$m" | awk '{print $4}' | tr ',' '\n' | grep -v '^dax' | paste -sd, -)
  kssh sudo systemctl stop docker docker.socket containerd krun-notify-agent
  kssh sudo umount "$mnt" || kssh sudo umount -l "$mnt"
  kssh sudo mount -t virtiofs "$(echo "$m" | awk '{print $1}')" "$mnt" -o "$opts,dax=$1"
  kssh sudo systemctl start krun-notify-agent containerd docker
  until kdocker info >/dev/null 2>&1; do sleep 1; done
  echo "# $(date '+%T') remount dax=$1: $(kssh grep " $mnt virtiofs" /proc/mounts)" | tee -a "$r14/engine.log"
}
elapsed() { local s; s=$(mono); "$@" >/dev/null 2>&1 || { echo fail; return; }; python3 -c "print('%.3f' % ($(mono) - $s))"; }
drop() { kssh sudo sysctl -q vm.drop_caches=3; }
truncate_test() { # mode
  head -c 67108864 /dev/urandom >"$t/trunc"
  kssh python3 - "$t/trunc" >"$r14/raw/dax-trunc-$1.txt" 2>&1 <<'EOF' &
import mmap, os, signal, sys, time
f = open(sys.argv[1], "rb"); m = mmap.mmap(f.fileno(), 0, prot=mmap.PROT_READ)
print("mapped", len(m), "sum", sum(m[i] for i in range(0, len(m), 16384)), flush=True)
time.sleep(4)
try:
    print("after host truncate, sum", sum(m[i] for i in range(0, len(m), 16384)), flush=True)
except Exception as e:
    print("exception", type(e).__name__, e, flush=True)
EOF
  local p=$!
  sleep 2; : >"$t/trunc"
  wait "$p"; local rc=$?
  echo "rc=$rc (-7/135 = SIGBUS in the guest process)" >>"$r14/raw/dax-trunc-$1.txt"
  sleep 1
  row "krun dax-$1 truncate_mapped_vm_alive 1 $(alive && echo yes || echo no) $(tail -2 "$r14/raw/dax-trunc-$1.txt" | tr ' ,\n' '_;;')"
}
reads() { # mode
  local i
  find "$corpus" -name '*.php' | head -20000 >"$t/list"
  [[ -f $t/big ]] || head -c 1073741824 /dev/zero >"$t/big"
  for i in 1 2 3; do
    drop; row "krun dax-$1 cat_20k_php_cold $i $(elapsed kssh sh -c "xargs cat < $t/list >/dev/null")"
    row "krun dax-$1 cat_20k_php_warm $i $(elapsed kssh sh -c "xargs cat < $t/list >/dev/null")"
    drop; row "krun dax-$1 big_1g_cold $i $(elapsed kssh dd if="$t/big" of=/dev/null bs=1M)"
    row "krun dax-$1 big_1g_warm $i $(elapsed kssh dd if="$t/big" of=/dev/null bs=1M)"
    "$here/bench-fs.sh" colima-krun "dax-$1" 2>/dev/null | grep -v find_warm_twice | sed 's/^/krun,/; s/,\([^,]*\)$/,'"$i"',\1/' | tee -a "$r14/$CSV"
  done
  row "krun dax-$1 krunkit_rss_mib 1 $(( $(ps -o rss= -p "$(krun_pid)") / 1024 ))"
  row "krun dax-$1 guest_buffcache_mib 1 $(kssh free -m | awk '/^Mem:/ {print $6}')"
}

# One fresh boot per mode: unmounting the share after DAX mappings hangs in virtio_fs_drain_queue (round 14b).
for mode in ${MODES:-always never}; do
  KRUN_LAB_LIB_DIR=$libdir KRUN_FS_DAX_MB=$mb krun_up "dax-$mb-$mode"
  echo "# dax lib: $(lsof -p "$(krun_pid)" -Fn | sed -n 's/^n\(.*libkrun.*\)/\1/p' | head -1 | sed "s#$lab/##"); window: $(kssh sudo grep -i virtio /proc/iomem | grep -v mmio | tr '\n' ' ')" | tee -a "$r14/engine.log"
  remount "$mode"
  "$here/correctness.sh" >"$r14/dax-correctness-$mode.txt" 2>&1
  "$here/round7-hold.sh" colima-krun notify "r14b-dax-$mode" >/dev/null 2>&1
  mv "$lab/results/round7/hold-r14b-dax-$mode.log" "$r14/raw/"
  row "krun dax-$mode hold_vm_alive 1 $(alive && echo yes || echo no)"
  reads "$mode"
  truncate_test "$mode"
  row "krun dax-$mode vm_alive_end 1 $(alive && echo yes || echo no)"
  kssh sudo dmesg >"$r14/raw/dax-dmesg-$mode.txt" 2>&1
  echo "# dmesg after $mode: $(grep -c 'WARNING' "$r14/raw/dax-dmesg-$mode.txt") WARNING, $(grep -c 'blocked for more' "$r14/raw/dax-dmesg-$mode.txt") hung task" | tee -a "$r14/engine.log"
done
grep -iE 'error|panic|dax' "$klog" | tail -20 >"$r14/raw/dax-krunkit-errors.txt"
echo "# krunkit.log error/dax lines: $(wc -l <"$r14/raw/dax-krunkit-errors.txt")" | tee -a "$r14/engine.log"
rm -rf "$t" "$lab/ctest"
krun_up dax-revert
echo "# revert: lib $(lsof -p "$(krun_pid)" -Fn | sed -n 's/^n\(.*libkrun.*\)/\1/p' | head -1 | sed "s#$lab/##") $(shasum -a 256 "$lab/lib/libkrun.1.dylib" | cut -c1-8); mounts: $(kssh grep " $mnt virtiofs" /proc/mounts)" | tee -a "$r14/engine.log"
