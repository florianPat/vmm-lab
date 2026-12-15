#!/usr/bin/env bash
# Usage: lando-on.sh <docker-context> <lando args...>
# Runs lando in the benchmark app against the engine behind a docker context, without touching /var/run/docker.sock.
# A Lando that follows DOCKER_HOST (the patched core) gets it per call; a released Lando strips DOCKER_*, so then the
# global docker context is switched for the run and back to desktop-linux on exit.
set -euo pipefail
. "$(dirname "$0")/app.sh"
ctx=$1; shift
sock=$(docker context inspect "$ctx" --format '{{.Endpoints.docker.Host}}')
backup=${LANDO_PROXY_BACKUP:-$(cd "$(dirname "$0")/.." && pwd)/results/round10/backup/lando-proxy}
cd "$APP_DIR"
# Own proxy cache key and fixed ports: the shared proxyCache would otherwise make the Docker Desktop Lando move its
# proxy off 80/443 on its next start. Quoted, so Lando keeps them as strings like the cached ones.
# LANDO_NORMAL_PROXY=1 keeps Lando's own cache key and ports, for runs where only this engine is up.
[[ -n ${LANDO_NORMAL_PROXY:-} ]] ||
  export LANDO_PROXY_CACHE=proxyCacheBench LANDO_PROXY_HTTP_PORT='"18080"' LANDO_PROXY_HTTPS_PORT='"18443"'
restore_proxy_files() {
  if [[ -d $backup ]] && grep -q 18080 ~/.lando/proxy/proxy-*.yml 2>/dev/null; then cp -p "$backup"/proxy-*.yml ~/.lando/proxy/; fi
}
if DOCKER_HOST=$sock lando config --path engineConfig 2>/dev/null | grep -q "${sock#unix://}"; then
  trap restore_proxy_files EXIT
  DOCKER_HOST=$sock lando "$@"
else
  export LANDO_ENGINE_CONFIG="{\"socketPath\":\"${sock#unix://}\",\"host\":\"127.0.0.1\",\"port\":2376}"
  echo "# $(date '+%F %T') context switch to $ctx" >&2
  docker context use "$ctx" >/dev/null
  trap 'docker context use desktop-linux >/dev/null; echo "# $(date "+%F %T") context back to desktop-linux" >&2; restore_proxy_files' EXIT
  lando "$@"
fi
