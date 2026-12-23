#!/usr/bin/env bash
# Usage: colima-ui.sh [path to ColimaUI.app]
# Opens ColimaUI (github.com/vnknowledge2014/colima-ui) with the environment krun.sh start uses, so a start or stop
# from the UI runs the lab colima, Lima and krunkit wrapper with the lab libkrun instead of whatever is in PATH.
set -euo pipefail
lab=$(cd "$(dirname "$0")" && pwd)
app=${1:-}
if [[ -z $app ]]; then
  app=$HOME/Applications/ColimaUI.app
  [[ -d $app ]] || app=/Applications/ColimaUI.app
fi
[[ -d $app ]] || { echo "ColimaUI.app not found; pass its path" >&2; exit 1; }
# A running instance keeps its old environment.
if pgrep -qf "$app/Contents/MacOS/"; then
  echo "ColimaUI is already running: quit it first (Cmd-Q, also from the menu bar icon)" >&2
  exit 1
fi
# macOS strips DYLD_* from bash and env, so the krunkit wrapper takes the lab library from KRUN_LAB_LIB.
open --env "PATH=$lab/notify-bin:$lab/bin:$lab/lima/_output/bin:$PATH" --env "KRUN_LAB_LIB=$lab/lib" -a "$app"
