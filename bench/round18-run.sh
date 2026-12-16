#!/usr/bin/env bash
# Usage: VZ_COLIMA_HOME=<dir> round18-run.sh p|ecore|mem|start|proxy [args]  -- runs round14-<block>.sh with
# round18-lib.sh: results in results/round18, engines krun, vmm and vz (round14-start.sh: all three by default).
set -uo pipefail
export R14_LIB=round18-lib.sh R14_ENGINES=${R14_ENGINES:-krun vmm vz}
exec "$(cd "$(dirname "$0")" && pwd)/round14-$1.sh" "${@:2}"
