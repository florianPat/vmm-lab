#!/usr/bin/env bash
# Usage: round29-micro.sh <order, e.g. "B P P B">   libB = lab/round28, libP = CACHE_SYMLINKS and max_pages 256 (lab/round29)
# Paths through a relative symlink, 1 GiB sequential reads with a cold guest cache, and a link the host retargets.
set -uo pipefail
lab=$(cd "$(dirname "$0")/.." && pwd); . "$lab/bench/app.sh"; ctx=colima-ktest; mkdir -p "$lab/results/round29"
out=$lab/results/round29/micro.csv; [[ -s $out ]] || echo "lib,run,test,value" >"$out"
w=$(mktemp -d "$lab/results/r29w.XXXXXX"); trap 'rm -r "$w"' EXIT
mkdir -p "$w/real/d" "$w/other/d"; echo one >"$w/real/d/f"; echo two2 >"$w/other/d/f"; ln -s real "$w/link"
dd if=/dev/urandom of="$w/big" bs=1m count=1024 2>/dev/null
n=0
for l in $1; do
  n=$((n + 1)); pct=$(pmset -g batt | grep -o '[0-9]*%' | tr -d %)
  ((pct >= 30)) || pmset -g batt | grep -q 'AC Power' || { echo "stop: battery $pct %" >&2; break; }
  bash "$lab/bench/round28-boot.sh" "$l" >/dev/null 2>&1; docker --context $ctx info >/dev/null || exit 1
  docker --context $ctx run --rm -i --privileged -v "$w:/w" -v /proc/sys/vm:/pc --entrypoint php "$PHP_IMAGE" -n -d memory_limit=1G -- "$l,$n" <<'P'
<?php
$l = $argv[1]; $us = function ($f) { $r = []; for ($p = 0; $p < 5; $p++) { $s = hrtime(true); for ($i = 0; $i < 5000; $i++) { clearstatcache(); $f(); } $r[] = (hrtime(true) - $s) / 5e6; } sort($r); return $r[2]; };
printf("%s,stat_direct_us,%.2f\n%s,stat_through_link_us,%.2f\n%s,readlink_us,%.2f\n", $l, $us(fn() => stat('/w/real/d/f')), $l, $us(fn() => stat('/w/link/d/f')), $l, $us(fn() => readlink('/w/link')));
foreach (['buffered', 'direct'] as $m) for ($p = 0; $p < 3; $p++) {
  file_put_contents('/pc/drop_caches', "1\n"); $s = hrtime(true);
  exec('dd if=/w/big of=/dev/null bs=1M ' . ($m == 'direct' ? 'iflag=direct ' : '') . '2>&1', $o, $rc);
  if ($rc) echo "$l,read_{$m}_FAILED,$rc\n"; else printf("%s,read_%s_mib_s,%.0f\n", $l, $m, 1024 / ((hrtime(true) - $s) / 1e9));
}
P
  c=$(docker --context $ctx run -d -v "$w:/w" --entrypoint sleep "$PHP_IMAGE" 100); bad=0
  for i in $(seq 10); do
    ((i % 2)) && t=other want=two2 || t=real want=one
    docker --context $ctx exec "$c" cat /w/link/d/f >/dev/null
    if ((i < 6)); then ln -sfn $t "$w/link"; else ln -s $t "$w/l2" && mv -fh "$w/l2" "$w/link"; fi
    sleep 0.4; [[ $(docker --context $ctx exec "$c" cat /w/link/d/f) == "$want" ]] || bad=$((bad + 1))
  done
  docker --context $ctx rm -f "$c" >/dev/null; ln -sfn real "$w/link"; echo "$l,$n,stale_link_of_10,$bad"
done | tee -a "$out"
