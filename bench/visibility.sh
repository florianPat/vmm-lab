#!/usr/bin/env bash
# Usage: visibility.sh <docker-context> <label> [timeout_s]
# How long a host change takes to show in a container that bind-mounts inotify-test/, with the
# guest's caches warm. Prints label,case,seconds (or timeout).
set -euo pipefail
lab=$(cd "$(dirname "$0")/.." && pwd)
ctx=$1 label=$2 max=${3:-70}
d=$lab/inotify-test
c=vis-probe
docker --context "$ctx" rm -f $c >/dev/null 2>&1 || true
# Empty the directory instead of replacing it: a container started within the entry timeout would
# bind-mount the removed directory and get ESTALE.
mkdir -p "$d"; find "$d" -mindepth 1 -delete; mkdir -p "$d/dir"; echo old > "$d/file"; echo x > "$d/dir/gone"; mkdir "$d/olddir"
docker --context "$ctx" run -d --name $c -v "$d:/t" alpine sleep 3600 >/dev/null
sleep ${SETTLE:-3}
# Warm the guest caches, including a negative entry for the names created later.
docker --context "$ctx" exec $c sh -c 'cat /t/file; ls /t /t/dir /t/olddir; stat /t/new /t/dir/new /t/newdir 2>/dev/null; true' >/dev/null
# wait_for <shell condition run in the container>
# Host clock from the change to the guest seeing it; includes one docker exec (~0.1 s).
wait_for() {
  docker --context "$ctx" exec $c timeout "$max" sh -c "while ! ( $1 ) >/dev/null 2>&1; do usleep 10000; done" || echo timeout
}
run() { # case, host action, guest condition
  local name=$1 act=$2 cond=$3 t0 r
  t0=$(python3 -c 'import time; print(time.time())')
  eval "$act"
  r=$(wait_for "$cond")
  [[ $r == timeout ]] || r=$(python3 -c "import time; print('%.3f' % (time.time()-$t0))")
  echo "$label,$name,$r"
}
run modify_file      'echo newer-content > "$d/file"'       'grep -q newer /t/file'
run create_file      'echo hi > "$d/new"'                   'test -e /t/new'
run create_in_dir    'echo hi > "$d/dir/new"'               'ls /t/dir | grep -q "^new$"'
run delete_file      'rm "$d/dir/gone"'                     '! ls /t/dir | grep -q "^gone$"'
run create_dir       'mkdir "$d/newdir"'                    'test -d /t/newdir'
run rename_dir       'mv "$d/olddir" "$d/moveddir"'         'test -d /t/moveddir && ! test -e /t/olddir'
docker --context "$ctx" rm -f $c >/dev/null
