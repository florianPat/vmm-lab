# shellcheck shell=bash
# Names of the benchmark app, a TYPO3 + Symfony web app run with Lando. Set the real ones in the untracked bench/local.env.
app_lab=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
if [[ -f $app_lab/bench/local.env ]]; then . "$app_lab/bench/local.env"; fi
: "${APP:=myapp-bench}"                    # Lando app name; containers are $APP-php-1, $APP-apache-1, ...
: "${APP_DIR:=$app_lab/app}"
: "${APP_STORM_DIR:=$app_lab/app-storm}"
: "${APP_HOST:=myapp.lndo.site}"
: "${APP_FE:=/}" "${APP_BE:=/typo3/}" "${APP_API:=/api/pages/}" "${APP_STATIC:=/robots.txt}"
: "${APP_DB:=myapp}" "${APP_DB_DUMP:=$APP_DIR/db.sql.gz}"
: "${PHP_IMAGE:=php:8.2-cli}"
