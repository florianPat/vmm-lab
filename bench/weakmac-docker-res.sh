#!/usr/bin/env bash
# Usage: weakmac-docker-res.sh weak|restore <backup-file>
# weak: Docker Desktop with 4 CPUs / 4 GiB; restore: the backed-up settings-store.json byte for byte.
# Docker Desktop must be stopped while the file changes, or it writes its in-memory settings back.
set -euo pipefail
f="$HOME/Library/Group Containers/group.com.docker/settings-store.json"
backup=$2
docker desktop stop >/dev/null 2>&1 || true
for _ in $(seq 60); do pgrep -f 'Docker Sailor.app' >/dev/null || break; sleep 1; done
if [[ $1 == weak ]]; then
  cmp -s "$f" "$backup" || { echo "settings differ from backup, not touching them" >&2; exit 1; }
  python3 - "$f" <<'PY'
import json, sys
d = json.load(open(sys.argv[1])); d["Cpus"] = 4; d["MemoryMiB"] = 4096
json.dump(d, open(sys.argv[1], "w"), indent=2)
PY
else
  cp -p "$backup" "$f"
fi
docker desktop start >/dev/null 2>&1 || docker desktop start
for _ in $(seq 120); do docker --context desktop-linux info >/dev/null 2>&1 && break; sleep 2; done
docker --context desktop-linux info --format 'NCPU {{.NCPU}} MemTotal {{.MemTotal}}'
