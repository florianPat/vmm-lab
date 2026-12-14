#!/usr/bin/env bash
# Usage: storm.sh <docker-context> <label>
# git checkout of another branch (416 modified files) in a second checkout of the app while a container bind-mounts it with
# warm caches; prints how many of those files still read stale in the container after 1, 5, 15 and 65 s.
set -euo pipefail
. "$(dirname "$0")/app.sh"
lab=$(cd "$(dirname "$0")/.." && pwd)
ctx=$1 label=$2 r=$APP_STORM_DIR c=storm-probe
cd "$r"
git checkout -q -f feature/env_file
git diff --name-only HEAD develop --diff-filter=M > $lab/inotify-test/storm-files
docker --context "$ctx" rm -f $c >/dev/null 2>&1 || true
docker --context "$ctx" run -d --name $c -v "$r:/r" -v "$lab/inotify-test/storm-files:/files:ro" alpine sleep 3600 >/dev/null
sleep "${SETTLE:-15}"
docker --context "$ctx" exec $c sh -c 'cd /r && xargs md5sum < /files > /dev/null'
git checkout -q -f develop
t0=$(date +%s)
for at in 1 5 15 65; do
  sleep $(( t0 + at - $(date +%s) ))
  host=$(xargs md5sum < $lab/inotify-test/storm-files | md5 -q)
  stale=$(docker --context "$ctx" exec $c sh -c 'cd /r && xargs md5sum < /files' | diff - <(xargs md5sum < $lab/inotify-test/storm-files) | grep -c '^<' || true)
  echo "$label,stale_after_${at}s,$stale"
done
git checkout -q -f feature/env_file
docker --context "$ctx" rm -f $c >/dev/null
rm -f $lab/inotify-test/storm-files
