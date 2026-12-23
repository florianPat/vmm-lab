#!/usr/bin/env bash
# Usage: krun.sh start [--cpu N] [--memory GiB] | stop | status | <any other colima command> [args]
# The daily VM is the installed release (~/.krun-lab, profile krun); this runs its colima on that profile. CPU and
# memory given to start are saved for later starts. Experiments run in throw-away profiles from the lab checkout.
set -euo pipefail
case ${1:-} in
  '' | -h | --help) echo "usage: krun.sh start [--cpu N] [--memory GiB] | stop | status | <colima command> [args]" >&2; exit 2 ;;
  *) exec "$HOME/.krun-lab/bin/krun-colima" "$1" -p krun "${@:2}" ;;
esac
