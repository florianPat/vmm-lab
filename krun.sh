#!/usr/bin/env bash
# Usage: krun.sh start [--cpu N] [--memory GiB] | stop | status | <any other colima command> [args]
# Runs the lab colima on the "krun" profile; start also loads the lab libkrun and host notify. CPU and memory given
# to start are saved for later starts. Homebrew's colima must not touch this profile: it rewrites its mount type.
set -euo pipefail
lab=$(cd "$(dirname "$0")" && pwd)
case ${1:-} in
  start) shift; KRUN_FS_NOTIFY=1 exec "$lab/bench/restart-krun.sh" lab "$@" ;;
  '' | -h | --help) echo "usage: krun.sh start [--cpu N] [--memory GiB] | stop | status | <colima command> [args]" >&2; exit 2 ;;
  *) PATH=$lab/bin:$lab/lima/_output/bin:$PATH exec colima "$1" -p krun "${@:2}" ;;
esac
