#!/usr/bin/env bash
# Usage: round30.sh setup | run <csv name> <runs>
# The same Vite and TYPO3 projects (results/r30, see the README) on the Mac, on a krun bind mount and in a named volume
# (for Vite only node_modules is in the volume). The sides take turns within every run.
# ENGINES="krun=colima-ktest orbstack=orbstack" compares engines (name=docker context); their order flips every run.
set -uo pipefail
lab=$(cd "$(dirname "$0")/.." && pwd); R=$lab/results/r30; side=$lab/bench/round30-side.sh
read -ra engines <<<"${ENGINES:-=colima-ktest}"
d() { docker --context "$ctx" "$@"; }
use() { ctx=${1#*=} pre=${1%%=*}; pre=${pre:+$pre-}; }
node_img=node:$(node -v | tr -d v)
c_node() { local v=$1; shift; d run --rm --init -v "$R:/r" -v "$lab/bench:/b:ro" -v r30npm:/root/.npm $v -w /r/krun/vite "$node_img" "$@"; }
c_php() { local v=$1; shift; d run --rm --init -v "$R:/r" -v "$lab/bench:/b:ro" $v r30php "$@"; }
VV="-v r30nm:/r/krun/vite/node_modules" VT="-v r30t3:/v"
case $1 in
  setup)
    mkdir -p "$R/native" "$R/krun"
    [[ -d $R/native/vite ]] || (cd "$R/native" && npm create -y vite@8 vite -- --template react-ts --no-interactive </dev/null &&
      cd vite && npm install --no-audit --no-fund antd @ant-design/icons lodash-es date-fns recharts) || exit 1
    [[ -d $R/krun/vite ]] || rsync -a --exclude node_modules "$R/native/vite" "$R/krun/"
    for e in "${engines[@]}"; do
      use "$e"; d pull -q "$node_img" || exit 1
      d build -q -t r30php - <<'D' || exit 1
FROM php:8.6-cli
RUN apt-get update -qq && apt-get install -yqq libicu-dev libzip-dev libpng-dev unzip >/dev/null && docker-php-ext-install -j4 intl zip gd >/dev/null
COPY --from=composer:2 /usr/bin/composer /usr/bin/composer
D
    done
    [[ -d $R/krun/t3 ]] || c_php "-w /r/krun -e COMPOSER_ALLOW_SUPERUSER=1" composer create-project --no-interaction -q typo3/cms-base-distribution:^14 t3 || exit 1
    for s in native krun; do # 1500 source modules, which the dev server serves one by one
      g=$R/$s/vite/src/gen; mkdir -p "$g"; cp "$lab/bench/round30-App.tsx" "$R/$s/vite/src/"; : >"$g/index.ts"
      for i in $(seq 1500); do
        echo "import { useState } from 'react'; export function C$i(p: { n: number }) { const [v, s] = useState<number>(p.n); return <button onClick={() => s(v + $i)}>{v}</button> }" >"$g/C$i.tsx"
        echo "export * from './C$i'" >>"$g/index.ts"
      done
      grep -q gen/index "$R/$s/vite/src/main.tsx" || printf "import * as gen from './gen/index'\n;(window as unknown as { gen: unknown }).gen = gen\n" >>"$R/$s/vite/src/main.tsx"
    done
    [[ -d $R/native/t3 ]] || cp -cR "$R/krun/t3" "$R/native/t3"
    s="vendor/bin/typo3 setup --no-interaction --force --driver=sqlite --admin-username=admin --admin-user-password=Bench-r30-local! --admin-email=a@example.org --project-name=bench --server-type=other --create-site=http://127.0.0.1:8199/"
    (cd "$R/native/t3" && php $s | tail -2); c_php "" sh -c "cd /r/krun/t3 && $s | tail -2"
    for e in "${engines[@]}"; do use "$e"; c_php "$VT" sh -c 'cp -a /r/krun/t3/. /v/'; done ;;
  run)
    out=$lab/results/${ROUND:-round30}; mkdir -p "$out"; f=$out/$2.csv; [[ -s $f ]] || echo "side,run,test,seconds" >"$f"
    for n in $(seq "$3"); do
      echo "# $(date +%T) $(pmset -g batt | grep -oE '[0-9]+%; [a-zA-Z ]+') $(pmset -g | grep lowpowermode | tr -s ' ') load$(uptime | sed 's/.*averages://')" | tee -a "$out/$2.log" >&2
      pct=$(pmset -g batt | grep -o '[0-9]*%' | tr -d %); ((pct >= 15)) || pmset -g batt | grep -q 'AC Power' || { echo "stop: battery $pct %" >&2; break; }
      order=("${engines[@]}"); ((n % 2)) || order=($(printf '%s\n' "${engines[@]}" | tail -r))
      (cd "$R/native/vite" && bash "$side" vite "native,$n")
      for e in "${order[@]}"; do use "$e"; c_node "" bash /b/round30-side.sh vite "${pre}bind,$n"; c_node "$VV" bash /b/round30-side.sh vite "${pre}volume,$n"; done
      (cd "$R/native/t3" && bash "$side" typo3 "native,$n")
      for e in "${order[@]}"; do use "$e"; c_php "-w /r/krun/t3" bash /b/round30-side.sh typo3 "${pre}bind,$n"; c_php "$VT -w /v" bash /b/round30-side.sh typo3 "${pre}volume,$n"; done
    done | tee -a "$f" ;;
esac
