#!/usr/bin/env bash
# Usage: krun.sh start [--cpu N] [--memory GiB] | stop | status
# Starts or stops the colima "krun" profile with the lab libkrun and host notify. CPU and memory given to start are saved for later starts.
set -euo pipefail
lab=$(cd "$(dirname "$0")" && pwd)
case ${1:-} in
  start) shift; KRUN_FS_NOTIFY=1 exec "$lab/bench/restart-krun.sh" lab "$@" ;;
  stop|status) PATH=$lab/bin:$lab/lima/_output/bin:$PATH exec colima "$1" krun ;;
  *) echo "usage: krun.sh start [--cpu N] [--memory GiB] | stop | status" >&2; exit 2 ;;
esac
