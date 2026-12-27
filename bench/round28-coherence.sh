#!/usr/bin/env bash
# Usage: round28-coherence.sh <docker-context>   host changes must show in guest listings, also after a listing that
# stopped early and with two readers at different places. Prints one line per failed round and a total.
set -uo pipefail
ctx=$1; lab=$(cd "$(dirname "$0")/.." && pwd); . "$lab/bench/app.sh"
dir=$(mktemp -d "$lab/results/r28coh.XXXXXX"); trap 'docker --context "$ctx" rm -f r28coh >/dev/null 2>&1; rm -r "$dir"' EXIT
for i in $(seq 600); do : >"$dir/base-$i"; done
docker --context "$ctx" run -d --name r28coh -v "$dir:/t" --entrypoint sleep "$PHP_IMAGE" 600 >/dev/null
bad=0
for r in $(seq 40); do
  case $((r % 4)) in
    0) : >"$dir/new-$r" ;;
    1) rm "$dir/base-$r" ;;
    2) mv "$dir/base-$r" "$dir/ren-$r" ;;
    3) : >"$dir/tmp" && rm "$dir/tmp" ;; # same names, new mtime
  esac
  sleep 0.4 # FSEvents latency
  want=$(ls "$dir" | sort | md5 -q)
  got=$(docker --context "$ctx" exec -i r28coh php -n <<'P'
<?php
$all = function ($h) { $n = []; while (($e = readdir($h)) !== false) if ($e != '.' && $e != '..') $n[] = $e; return $n; };
$sum = function ($n) { sort($n, SORT_STRING); return md5(implode("\n", $n) . "\n"); };
$h = opendir('/t'); readdir($h); closedir($h);
$a = opendir('/t'); $first = []; for ($i = 0; $i < 400; $i++) { $e = readdir($a); if ($e != '.' && $e != '..') $first[] = $e; }
$b = $all(opendir('/t'));
echo implode(' ', array_unique([$sum(array_merge($first, $all($a))), $sum($b), $sum($all(opendir('/t')))]));
P
)
  [[ $got == "$want" ]] || { echo "round $r: want $want got $got"; bad=$((bad + 1)); }
done
echo "coherence $ctx: $bad of 40 rounds wrong"
