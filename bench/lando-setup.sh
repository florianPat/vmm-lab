#!/usr/bin/env bash
# Usage: lando-setup.sh <docker-context> <label>
# First start of the benchmark app on an engine, then a timed DB import. CSV: label,test,seconds
set -euo pipefail
. "$(dirname "$0")/app.sh"
ctx=$1 label=$2
here=$(cd "$(dirname "$0")" && pwd)
now() { python3 -c 'import time; print(time.monotonic())'; }
s=$(now)
"$here/lando-on.sh" "$ctx" start >"$here/../results/setup-$label.log" 2>&1 || true
python3 -c "print('$label,lando_first_start_with_build,%.2f' % ($(now) - $s))"
docker --context "$ctx" restart "$APP-apache-1" >/dev/null
s=$(now)
gunzip -c "$APP_DB_DUMP" | docker --context "$ctx" exec -i "$APP-database-1" mysql -u root "$APP_DB"
python3 -c "print('$label,db_import,%.2f' % ($(now) - $s))"
"$here/lando-on.sh" "$ctx" typo3 database:updateschema >/dev/null 2>&1
