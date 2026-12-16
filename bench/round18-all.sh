#!/usr/bin/env bash
# Usage: VZ_COLIMA_HOME=<dir> round18-all.sh  -- the round 18 order: P blocks, memory, start times, proxy, E-cores;
# one engine up at a time. Progress lines "### <time> <block> <engine> [exit n]" on stdout.
here=$(cd "$(dirname "$0")" && pwd)
step() { echo "### $(date '+%F %T') $*"; "$here/round18-run.sh" "$@"; echo "### $(date '+%F %T') $* exit $?"; }
step p vmm
step p vz
for e in krun vmm vz; do step mem "$e"; done
step start 3
step proxy krun
step proxy vz
for e in krun vmm vz; do step ecore "$e"; done
. "$here/round18-lib.sh"; all_down
echo "### $(date '+%F %T') ALLDONE"
