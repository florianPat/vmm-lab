#!/usr/bin/env bash
# Usage: weakmac-restore.sh  -- puts the krun profile and Docker Desktop back to the values backed up in
# results/weakmac/backup, verifies both and leaves krun stopped, Docker Desktop running, context desktop-linux.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
. "$here/weakmac-lib.sh"
b=$wres/backup
colima stop krun >/dev/null 2>&1
cp -p "$b/krun-colima.yaml" ~/.colima/krun/colima.yaml
cp -p "$b/lima-colima.yaml" ~/.colima/_lima/colima-krun/colima.yaml
cp -p "$b/lima.yaml" ~/.colima/_lima/colima-krun/lima.yaml
KRUN_FS_NOTIFY=1 KRUN_FS_ATTR_TIMEOUT_MS=60000 KRUN_FS_ENTRY_TIMEOUT_MS=60000 KRUN_FS_CACHE=always \
  KRUN_FS_QUEUES=4 "$here/restart-krun.sh" lab >/dev/null 2>&1
echo "krun guest: nproc $(colima ssh -p krun -- nproc), MemTotal $(colima ssh -p krun -- awk '/MemTotal/{print $2}' /proc/meminfo) kB, poll_us $(colima ssh -p krun -- cat /sys/module/virtiofs/parameters/poll_us)"
colima stop krun >/dev/null 2>&1
colima list
if pgrep -f 'Docker Sailor.app' >/dev/null || ! cmp -s "$b/settings-store.json" "$HOME/Library/Group Containers/group.com.docker/settings-store.json"; then
  "$here/weakmac-docker-res.sh" restore "$b/settings-store.json"
else
  docker desktop start >/dev/null 2>&1
  for _ in $(seq 120); do docker --context desktop-linux info >/dev/null 2>&1 && break; sleep 2; done
fi
docker context use desktop-linux >/dev/null
docker info --format 'Docker Desktop: NCPU {{.NCPU}} MemTotal {{.MemTotal}}'
cmp "$b/settings-store.json" "$HOME/Library/Group Containers/group.com.docker/settings-store.json" && echo "settings-store.json identical to backup"
docker run --rm alpine:3 echo "smoke ok"
docker context ls | grep '\*'
