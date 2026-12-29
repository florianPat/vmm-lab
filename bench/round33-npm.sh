# sm.sh <label> <P|E> <load 0|1> "<fast...>" <rounds>: like npm2.sh with the small project; every engine on the same cores
R=$HOME/projects/vmm-lab/results/r33; NV=$(node -v | tr -d v); F="$HOME/.krtest/|/Applications/OrbStack.app/"
pol(){ for p in $(pgrep -f "$F"); do taskpolicy $1 -p $p 2>/dev/null; done; }
trap 'pol -B; [ -n "$L" ] && kill $L 2>/dev/null' EXIT
docker --context colima-ktest rm -f s33 >/dev/null 2>&1; docker --context orbstack rm -f s33 >/dev/null 2>&1
docker --context colima-ktest run -d --init --name s33 --privileged -v /sys/module/virtiofs/parameters:/par -v $R/small:/w -v $R/cache:/c -w /w node:$NV sleep 9999 >/dev/null
docker --context orbstack run -d --init --name s33 -v $R/small:/w -v $R/cache:/c -w /w node:$NV sleep 9999 >/dev/null
[ $2 = E ] && pol -b
L=; if [ $3 = 1 ]; then n=11; b=; [ $2 = E ] && { n=6; b="taskpolicy -c background"; }; for i in $(seq $n); do $b perl -e 'alarm 200; 1 while 1' 2>/dev/null & L="$L $!"; done; fi
C='rm -rf node_modules; m=$EPOCHREALTIME; npm ci --prefer-offline --no-audit --no-fund --silent --cache /c >/dev/null 2>&1 || echo FAIL; e=$EPOCHREALTIME; awk "BEGIN{printf \"%.2f %.2f\n\",$m-$s,$e-$m}"'
for r in $(seq $5); do for v in $4; do if [ $v = orb ]; then o=$(docker --context orbstack exec s33 bash -c "s=\$EPOCHREALTIME; $C"); else o=$(docker --context colima-ktest exec s33 bash -c "echo $v > /par/fast; s=\$EPOCHREALTIME; $C"); fi; echo "$v $o"; done; done | awk -v l="$1 $2 load=$3" '{r[$1]=r[$1]" "$2; c[$1]=c[$1]" "$3; a[$1]+=$2; b[$1]+=$3; n[$1]++} END{for(v in n) printf "%s fast=%s rm %.2f (%s ) ci %.2f (%s )\n",l,v,a[v]/n[v],r[v],b[v]/n[v],c[v]}' | sort
docker --context colima-ktest rm -f s33 >/dev/null; docker --context orbstack rm -f s33 >/dev/null
