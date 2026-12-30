#!/usr/bin/env bash
# Usage: round37-mthp.sh <csv> <runs>. Anonymous memory in larger folios (sizes in kB per arm, "" = as shipped), alternating.
set -uo pipefail
lab=$(cd "$(dirname "$0")/.." && pwd); R=$lab/results/r30; f=$1; T=/sys/kernel/mm/transparent_hugepage; [[ -s $f ]] || echo side,run,test,seconds >"$f"
d() { docker --context colima-ktest "$@" </dev/null; }
vm() { docker --context colima-ktest run --rm -i --privileged --pid=host r30php nsenter -t 1 -m -u -n -i bash 2>/dev/null; }
now() { perl -MTime::HiRes=time -e 'printf "%.3f", time'; }
t() { local n=$1 s; shift; s=$(now); "$@" >/dev/null 2>&1; echo "$a,$i,$n,$(echo "$(now) - $s" | bc)"; }
node_() { d run --rm --init -v "$R:/r" -v "$lab/bench:/b:ro" -v r30npm:/root/.npm -w /r/krun/vite node:24.20.0 "$@"; }
starts() { for _ in $(seq 10); do d run --rm node:24.20.0 true; done; }
arms=("off:" "16:16" "16-64:16 32 64" "16-128:16 32 64 128")
for i in $(seq "$2"); do
  for k in $(seq 0 3); do
    x=${arms[$(((k + i) % 4))]} a=${arms[$(((k + i) % 4))]%%:*}
    echo "for f in $T/hugepages-{16,32,64,128}kB; do echo never >\$f/enabled; done; for s in ${x#*:}; do echo always >$T/hugepages-\${s}kB/enabled; done" | vm
    node_ sh -c 'for i in 1 2 3; do s=$(date +%s%N); node node_modules/vite/bin/vite.js build >/dev/null 2>&1; e=$(date +%s%N); echo build,$(((e-s)/1000000)); done; for i in 1 2; do echo dev_warm,$(node /b/round30-dev.mjs 2>/dev/null); done; node /r/krun/cpu.js | awk "/alloc|json|regex/{print \$1\",\"\$2}"' | awk -F, -v p="$a,$i" '{print p "," $1 "," ($1 == "dev_warm" ? $2 : $2 / 1000)}'
    d run --rm --init -v "$R:/r" -v r30t3:/v -w /v r30php bash /r/krun/one.sh "$a,$i" warm; d run --rm --init -v "$R:/r" -v r30t3:/v -w /v r30php bash /r/krun/one.sh "$a,$i" hot | sed 's/hot/typo3_flush_volume/'
    t start_x10 starts
  done
done | tee -a "$f"
echo "for f in $T/hugepages-{16,32,64,128}kB; do echo never >\$f/enabled; done" | vm
