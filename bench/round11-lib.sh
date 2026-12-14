# Sourced by the round11-*.sh scripts: round 8 helpers with results in results/round11, and a krun start
# in the recommended config that never touches the global docker context (Docker Desktop stays in use).
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/round8-lib.sh"
r8=$lab/results/round11
r11=$r8
mkdir -p "$r11"
kdocker() { docker --context colima-krun "$@"; }
kssh() { colima ssh -p krun -- "$@"; }

# --activate=false is saved to colima.yaml; krun_stop puts the original back.
krun_start() {
  local _
  [[ -f $r11/backup/colima.yaml ]] || cp -p ~/.colima/krun/colima.yaml "$r11/backup/colima.yaml"
  for _ in 1 2 3; do
    colima stop krun >/dev/null 2>&1 || true
    colima status krun >/dev/null 2>&1 || break
  done
  DYLD_LIBRARY_PATH=$lab/lib KRUN_LAB_LIB=$lab/lib PATH=$lab/notify-bin:$PATH \
    KRUN_HALT_POLL_US=0 KRUN_FS_ATTR_TIMEOUT_MS=60000 KRUN_FS_ENTRY_TIMEOUT_MS=60000 \
    KRUN_FS_CACHE=always KRUN_FS_QUEUES=4 \
    colima start krun --activate=false >"$r11/last-start.log" 2>&1 || { tail -5 "$r11/last-start.log"; return 1; }
  kdocker info >/dev/null
  until kssh systemctl is-active -q krun-notify-agent 2>/dev/null; do sleep 1; done
  local pid
  pid=$(pgrep -f 'bin/krunkit .*colima-krun' | head -1)
  echo "# krun: lib $(lsof -p "$pid" -Fn | sed -n 's/^n\(.*libkrun.*\)/\1/p' | head -1) ($(shasum -a 256 "$lab/lib/libkrun.1.dylib" | cut -c1-8)), poll_us $(kssh cat /sys/module/virtiofs/parameters/poll_us), context $(docker context show)" >&2
}

krun_stop() {
  colima stop krun >/dev/null 2>&1 || true
  cp -p "$r11/backup/colima.yaml" ~/.colima/krun/colima.yaml
}
