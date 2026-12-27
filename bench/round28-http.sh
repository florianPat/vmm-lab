#!/usr/bin/env bash
# Usage: round28-http.sh up|down|run <docker-context> [label]
# The app's Apache + PHP-FPM without Lando, proxy or database: what http_static_x50 (a Symfony 404) and api_warm share.
# run: 40 requests from the php container after 10 warm-up ones. CSV: label,test,p50_ms,min_ms,php_user_ms,php_sys_ms
set -euo pipefail
. "$(dirname "$0")/app.sh"
cmd=$1 ctx=$2 label=${3:-$2}
A=${APACHE_IMAGE:-${PHP_IMAGE%/php:*}/apache:2.4-next}
d() { docker --context "$ctx" "$@"; }
case $cmd in
  up)
    d network create r28 >/dev/null
    d run -d --name r28php --network r28 --network-alias php -w /var/www/html/cms ${R28_PHP_ARGS:-} \
      -v "$APP_DIR/app/cms:/var/www/html/cms" -v "$APP_DIR/app/api:/var/www/html/api" "$PHP_IMAGE" >/dev/null
    d run -d --name r28apache --network r28 --network-alias apache -e PHP_UPSTREAM=php -e DOCUMENT_ROOT=/var/www/html/ \
      -v "$APP_DIR/app/cms:/var/www/html/cms" -v "$APP_DIR/app/api:/var/www/html/api" "$A" >/dev/null
    d exec -u 0 r28apache sh -c "echo 'Alias ${APP_STATIC%/*} /var/www/html/api/public' >>/usr/local/apache2/conf/httpd.conf"
    d restart -t 1 r28apache >/dev/null ;;
  down) d rm -f r28php r28apache >/dev/null; d network rm r28 >/dev/null ;;
  run)
    d exec -i r28php php -n -- "$label" "$APP_HOST" "$APP_STATIC" <<'P' ;;
<?php
[, $label, $host, $path] = $argv;
$err = fopen('php://stderr', 'w');
function cpu() { // summed utime, stime of all php-fpm processes, in ticks
  $u = $s = 0;
  foreach (glob('/proc/[0-9]*/stat') as $f) {
    $l = @file_get_contents($f);
    if ($l && str_contains($l, '(php-fpm')) { $p = explode(' ', substr($l, strrpos($l, ')') + 2)); $u += $p[11]; $s += $p[12]; }
  }
  return [$u, $s];
}
function req($host, $path) {
  global $err;
  $t = hrtime(true);
  $c = @file_get_contents("http://apache$path", false, stream_context_create(['http' => ['header' => "Host: $host\r\nConnection: close", 'ignore_errors' => true]]));
  if ($c === false) { fwrite($err, "request failed\n"); exit(1); }
  return [(hrtime(true) - $t) / 1e6, $http_response_header[0], strlen($c)];
}
for ($i = 0; $i < 10; $i++) req($host, $path);
$a = cpu(); $t = [];
for ($i = 0; $i < 40; $i++) { [$ms, $st, $len] = req($host, $path); $t[] = $ms; }
$b = cpu(); sort($t);
fwrite($err, "# $st, $len bytes\n");
printf("%s,http404,%.1f,%.1f,%.1f,%.1f\n", $label, $t[20], $t[0], ($b[0] - $a[0]) * 10 / 40, ($b[1] - $a[1]) * 10 / 40);
P
esac
