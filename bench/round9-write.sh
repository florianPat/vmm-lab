#!/usr/bin/env bash
# Usage: [MODES="normal ecore bg"] round9-write.sh krun|vmm <label> [runs]  -- round7-write.sh on the bind mount,
# [runs] times (default 3) per mode. normal: unpinned. ecore (krun only): krun restarted with KRUN_LAB_ECORE=1, i.e.
# krunkit under darwin background (efficiency cores) but with the default disk I/O policy. bg: the weak-Mac method,
# taskpolicy -b on the running VM processes, which also throttles their disk I/O. Rows label[-e|-bg],test,seconds
# go to results/round9/write.csv. krun is left running unpinned in the normal configuration.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
. "$here/round9-lib.sh"
vm=$1 label=$2 runs=${3:-3}
ctx=colima-krun; [[ $vm == vmm ]] && ctx=desktop-linux; [[ $vm == vz ]] && ctx=colima-vz
for mode in ${MODES:-normal ecore}; do
  l=$label
  case $mode in
    ecore) l=$label-e; KRUN_LAB_ECORE=1 krun_rec ;;
    bg) l=$label-bg; pin "$vm" on ;;
  esac
  for i in $(seq "$runs"); do
    power_gate "write $l $i"
    "$here/round7-write.sh" "$ctx" "$l" bind 2>/dev/null | grep -v host_files | tee -a "$r8/write.csv"
  done
  case $mode in
    ecore) krun_rec ;;
    bg) pin "$vm" off ;;
  esac
done
