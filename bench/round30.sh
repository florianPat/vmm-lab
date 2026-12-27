#!/usr/bin/env bash
# Usage: round30.sh setup | run <csv name> <runs>
# The same Vite and TYPO3 projects (results/r30, see the README) on the Mac, on a krun bind mount and in a named volume
# (for Vite only node_modules is in the volume). The sides take turns within every run.
set -uo pipefail
lab=$(cd "$(dirname "$0")/.." && pwd); R=$lab/results/r30; side=$lab/bench/round30-side.sh
d() { docker --context colima-ktest "$@"; }
node_img=node:$(node -v | tr -d v)
c_node() { local v=$1; shift; d run --rm --init -v "$R:/r" -v "$lab/bench:/b:ro" -v r30npm:/root/.npm $v -w /r/krun/vite "$node_img" "$@"; }
c_php() { local v=$1; shift; d run --rm --init -v "$R:/r" -v "$lab/bench:/b:ro" $v r30php "$@"; }
VV="-v r30nm:/r/krun/vite/node_modules" VT="-v r30t3:/v"
case $1 in
  setup)
    for s in native krun; do # 1500 source modules, which the dev server serves one by one
      g=$R/$s/vite/src/gen; mkdir -p "$g"; cp "$lab/bench/round30-App.tsx" "$R/$s/vite/src/"; : >"$g/index.ts"
      for i in $(seq 1500); do
        echo "import { useState } from 'react'; export function C$i(p: { n: number }) { const [v, s] = useState<number>(p.n); return <button onClick={() => s(v + $i)}>{v}</button> }" >"$g/C$i.tsx"
        echo "export * from './C$i'" >>"$g/index.ts"
      done
      grep -q gen/index "$R/$s/vite/src/main.tsx" || printf "import * as gen from './gen/index'\n;(window as unknown as { gen: unknown }).gen = gen\n" >>"$R/$s/vite/src/main.tsx"
    done
    cp -cR "$R/krun/t3" "$R/native/t3"
    c_php "$VT" sh -c 'cp -a /r/krun/t3/. /v/'
    s="vendor/bin/typo3 setup --no-interaction --force --driver=sqlite --admin-username=admin --admin-user-password=Bench-r30-local! --admin-email=a@example.org --project-name=bench --server-type=other --create-site=http://127.0.0.1:8199/"
    (cd "$R/native/t3" && php $s | tail -2); c_php "$VT" sh -c "cd /r/krun/t3 && $s | tail -2; cd /v && $s | tail -2" ;;
  run)
    out=$lab/results/round30; mkdir -p "$out"; f=$out/$2.csv; [[ -s $f ]] || echo "side,run,test,seconds" >"$f"
    for n in $(seq "$3"); do
      echo "# $(date +%T) $(pmset -g batt | grep -oE '[0-9]+%; [a-zA-Z ]+') $(pmset -g | grep lowpowermode | tr -s ' ') load$(uptime | sed 's/.*averages://')" | tee -a "$out/$2.log" >&2
      pct=$(pmset -g batt | grep -o '[0-9]*%' | tr -d %); ((pct >= 15)) || pmset -g batt | grep -q 'AC Power' || { echo "stop: battery $pct %" >&2; break; }
      (cd "$R/native/vite" && bash "$side" vite "native,$n"); c_node "" bash /b/round30-side.sh vite "bind,$n"; c_node "$VV" bash /b/round30-side.sh vite "volume,$n"
      (cd "$R/native/t3" && bash "$side" typo3 "native,$n"); c_php "-w /r/krun/t3" bash /b/round30-side.sh typo3 "bind,$n"; c_php "$VT -w /v" bash /b/round30-side.sh typo3 "volume,$n"
    done | tee -a "$f" ;;
esac
