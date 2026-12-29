# long.sh <fast> <seconds> <hog GiB>: repeated installs while the guest reclaims memory; every tree must be identical
R=$HOME/projects/vmm-lab/results/r33; NV=$(node -v | tr -d v); D="docker --context colima-ktest"; cp $HOME/projects/vmm-lab/bench/round33-sum.sh $R/sum.sh
$D rm -f lr hog >/dev/null 2>&1
$D run -d --init --name lr --privileged -v /proc/sys/vm:/vm -v /sys/module/virtiofs/parameters:/par -v $R:/r -v $R/small:/w -v $R/cache:/c -w /w node:$NV sleep 99999 >/dev/null
$D exec lr sh -c "echo $1 > /par/fast"
[ $3 = 0 ] || $D run -d --name hog node:$NV node -e "const a=[];for(let i=0;i<$3*4;i++){a.push(Buffer.alloc(268435456,1))};setInterval(()=>a.forEach(b=>{for(let j=0;j<b.length;j+=4096)b[j]++}),5000)" >/dev/null
$D exec -d lr sh -c 'while sleep 0.7; do echo 2 > /proc/sys/vm/drop_caches; done'
e=$((SECONDS+$2)); n=0; while [ $SECONDS -lt $e ]; do
$D exec lr bash -c 'rm -rf node_modules && npm ci --prefer-offline --no-audit --no-fund --silent --cache /c >/dev/null 2>&1 || echo FAIL; bash /r/sum.sh node_modules' ; (cd $R/small; find node_modules -type f | wc -l); n=$((n+1)); done | sort | uniq -c
$D exec lr sh -c 'echo 0 > /par/fast; grep -E "MemAvailable|MemFree" /proc/meminfo'; $D inspect -f 'hog running {{.State.Running}}' hog 2>/dev/null; $D rm -f lr hog >/dev/null 2>&1
~/.krtest/bin/krun-colima ssh -p ktest -- sudo dmesg | grep -iE 'bug:|oops|warn|hung|lockup|out of memory|stall' | grep -v 'Kernel command' | tail -5; rm -f $R/sum.sh
