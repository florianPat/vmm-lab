#!/usr/bin/env bash
# Usage: round28-ab.sh <order, e.g. "A B B A A B">
# Fresh boot per step on the throw-away install ~/.krtest (profile ktest) with libA/libB.dylib, containers from
# round28-http.sh. Rows: the Symfony 404 (3 blocks of 40), listing 500 vendor directories (5 passes), and both again
# after every directory was opened and abandoned once.
set -uo pipefail
lab=$(cd "$(dirname "$0")/.." && pwd); out=$lab/results/round28; T=$HOME/.krtest; ctx=colima-ktest
[[ -s $out/ab.csv ]] || echo "lib,run,test,p50,min,user_ms,sys_ms" >"$out/ab.csv"
list() { # early|full
  docker --context $ctx exec -i r28php php -n -- /var/www/html/api/vendor "$1" <<'P'
<?php
$d = [$argv[1]];
for ($i = 0; $i < count($d) && count($d) < 500; $i++) foreach (scandir($d[$i]) as $n)
  if ($n[0] != '.' && is_dir("$d[$i]/$n") && !is_link("$d[$i]/$n")) $d[] = "$d[$i]/$n";
$r = [];
for ($p = 0; $p < 5; $p++) {
  $s = hrtime(true);
  foreach ($d as $x) { $h = opendir($x); if ($argv[2] == 'early') readdir($h); else while (readdir($h) !== false); closedir($h); }
  $r[] = (hrtime(true) - $s) / 1e3 / count($d);
}
sort($r); printf("%.1f,%.1f,,\n", $r[2], $r[0]);
P
}
n=0
for l in $1; do
  n=$((n + 1)); bash "$lab/bench/round28-boot.sh" "$l" || exit 1; sleep 2
  for i in 1 2 3; do bash "$lab/bench/round28-http.sh" run $ctx "$l,$n" 2>/dev/null; done
  echo "$l,$n,list_us,$(list full)"
  docker --context $ctx restart -t 1 r28php >/dev/null; "$T/bin/krun-colima" ssh -p ktest -- sudo sh -c 'echo 2 >/proc/sys/vm/drop_caches'; sleep 1
  list early >/dev/null
  echo "$l,$n,list_after_early_stop_us,$(list full)"
  bash "$lab/bench/round28-http.sh" run $ctx "$l,$n" 2>/dev/null | sed 's/http404/http404_after_early_stop/'
done | tee -a "$out/ab.csv"
echo ABDONE
