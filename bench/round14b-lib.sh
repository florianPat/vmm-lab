# shellcheck shell=bash
# Sourced by the round14b-*.sh scripts: the round 14 helpers (krun_up, vmm_up, kdocker, kssh, ...) with results in
# results/round14b. CSV rows: engine,label,test,run,value[,unit]
export R14_RESULTS
R14_RESULTS=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/results/round14b
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/round14-lib.sh"
mkdir -p "$r14/raw"
row() { echo "$*" | tr ' ' ',' | tee -a "$r14/${CSV:-misc.csv}"; }
# Restart the running krun VM through limactl (not colima, which clears the network directory) on a user-v2 network
# started by hand with an MTU: [mtu]. Without mtu, Lima starts its own network again. Same env as krun_up.
krun_relima_mtu() {
  local ha N=~/.colima/_lima/_networks/user-v2 limactl=$lab/lima/_output/bin/limactl upid envs
  # the env krun_up and restart-krun.sh lab give colima (ps eww truncates it, so it is rebuilt here)
  local lib=${KRUN_LAB_LIB_DIR:-$lab/lib}
  envs=(LIMA_HOME="$HOME/.colima/_lima" LIMA_SSH_PORT_FORWARDER=true LIMA_INSTANCE=colima-krun
    PATH="$lab/notify-bin:$lab/bin:$lab/lima/_output/bin:$PATH" DYLD_LIBRARY_PATH="$lib" KRUN_LAB_LIB="$lib"
    KRUN_HALT_POLL_US="${KRUN_HALT_POLL_US-0}" KRUN_FS_NOTIFY=1 KRUN_FS_ATTR_TIMEOUT_MS=60000
    KRUN_FS_ENTRY_TIMEOUT_MS=60000 KRUN_FS_CACHE=always KRUN_FS_QUEUES=4 KRUN_BALLOON_REPLACE=1)
  [[ -n ${KRUN_FS_DAX_MB:-} ]] && envs+=(KRUN_FS_DAX_MB="$KRUN_FS_DAX_MB")
  ha=$(pgrep -f 'limactl hostagent .*colima-krun' | head -1)
  [[ -n $ha ]] || { echo "# krun not running" >&2; return 1; }
  upid=$(cat "$N/usernet_user-v2.pid")
  env "${envs[@]}" "$limactl" stop colima-krun >"$r14/raw/relima.log" 2>&1
  # limactl stop leaves the user-v2 daemon running (colima stop ends it); end it so the next one owns the sockets
  kill "$upid" 2>/dev/null
  while kill -0 "$upid" 2>/dev/null; do sleep 0.5; done
  if [[ -n ${1:-} ]]; then
    nohup "$limactl" usernet -p "$N/usernet_user-v2.pid" -e "$N/user-v2_ep.sock" --listen-qemu "$N/user-v2_qemu.sock" \
      --listen "$N/user-v2_fd.sock" --subnet 192.168.5.0/24 --mtu "$1" >"$r14/raw/usernet-mtu.log" 2>&1 &
    until [[ -S $N/user-v2_fd.sock && -s $N/usernet_user-v2.pid ]]; do sleep 0.5; done
  fi
  env "${envs[@]}" "$limactl" start colima-krun >>"$r14/raw/relima.log" 2>&1 || { tail -5 "$r14/raw/relima.log"; return 1; }
  until kssh systemctl is-active -q krun-notify-agent 2>/dev/null; do sleep 1; done
  echo "# $(date '+%T') krun via limactl, usernet: $(ps -o args= -p "$(cat "$N/usernet_user-v2.pid")" | grep -o -- '--mtu.*' || echo default); eth0 $(kssh cat /sys/class/net/eth0/mtu); lib $(lsof -p "$(krun_pid)" -Fn | sed -n 's/^n\(.*libkrun.*\)/\1/p' | head -1 | sed "s#$lab/##")" | tee -a "$r14/engine.log" >&2
}
