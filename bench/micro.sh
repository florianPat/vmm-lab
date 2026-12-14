#!/usr/bin/env bash
# Usage: micro.sh <docker-context> <label>
# Separates CPU, syscall, FUSE and container-network cost inside the running bench app. CSV: label,test,seconds
set -euo pipefail
. "$(dirname "$0")/app.sh"
ctx=$1 label=$2
x() { docker --context "$ctx" exec "$APP-php-1" sh -c "$1"; }
t() {
  local name=$1 cmd=$2
  printf '%s,%s,' "$label" "$name"
  x "php -n -r '\$s=microtime(true); exec(\$argv[1]); printf(\"%.3f\\n\", microtime(true)-\$s);' '$cmd >/dev/null 2>&1'"
}
t php_cpu_loop 'php -n -r "for(\$i=0;\$i<30000000;\$i++){}"'
t stat_overlay_200k 'php -n -r "for(\$i=0;\$i<200000;\$i++){clearstatcache(); stat(\"/usr/local/bin/php\");}"'
t stat_bind_200k 'php -n -r "for(\$i=0;\$i<200000;\$i++){clearstatcache(); stat(\"/var/www/html/api/composer.json\");}"'
t scandir_bind_2k 'php -n -r "for(\$i=0;\$i<2000;\$i++){scandir(\"/var/www/html/api/src/Controller\");}"'
t open_read_bind_20k 'php -n -r "for(\$i=0;\$i<20000;\$i++){file_get_contents(\"/var/www/html/api/composer.json\");}"'
t http_static_x50 "for i in \$(seq 50); do curl -s -o /dev/null -H \"Host: $APP_HOST\" http://apache$APP_STATIC; done"
