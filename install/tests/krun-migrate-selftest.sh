#!/bin/bash
# Self-test of krun-migrate's space formula, version check and Colima layout detection (no VM, no docker).
set -euo pipefail
. "$(dirname "$0")/../files/krun-migrate"
fails=0
t() { # <label> <expected> <command...>
  local want=$1 label=$2; shift 2
  local got; got=$("$@" 2>&1) && got="ok${got:+ $got}" || got="no${got:+ $got}"
  if [[ $got == "$want"* ]]; then echo "ok    $label"; else echo "FAIL  $label: '$got', expected '$want'"; fails=1; fi
}
g=$gib
t ok "nothing to copy, 5 GiB free"         space_ok 0 $((5 * g))
t no "nothing to copy, just under 5 GiB"   space_ok 0 $((5 * g - 1))
t ok "10 GiB copy needs 15 GiB free"       space_ok $((10 * g)) $((15 * g))
t no "10 GiB copy, 14.9 GiB free"          space_ok $((10 * g)) $((15 * g - 1))
t ok "100 GiB copy needs 110 GiB free"     space_ok $((100 * g)) $((110 * g))
t no "100 GiB copy, 109.9 GiB free"        space_ok $((100 * g)) $((110 * g - 1))
t ok "29.1.3 newer than 28.5.1"            newer 29.1.3 28.5.1
t no "28.5.1 not newer than 29.1.3"        newer 28.5.1 29.1.3
t no "same version"                        newer 29.1.3 29.1.3
t ok "29.10.0 newer than 29.9.9"           newer 29.10.0 29.9.9
t no "suffixes ignored"                    newer 28.2.2+dfsg1 28.2.2
t ok "patch level"                         newer 29.1.4-rc.1 29.1.3

h=$(mktemp -d); trap 'rm -rf "$h"' EXIT
prof() { # <profile> <runtime> <instance> <disk file or ""> <bytes>
  mkdir -p "$h/$1" "$h/_lima/$3"
  echo "runtime: $2" >"$h/$1/colima.yaml"
  [[ -z $4 ]] || { mkdir -p "$(dirname "$h/$4")"; printf "$5" >"$h/$4"; }
}
prof raw docker colima-raw _lima/_disks/colima-raw/datadisk '\0\0\0\0'
prof qcow docker colima-qcow _lima/_disks/colima-qcow/datadisk 'QFI\373'
prof old docker colima-old _lima/colima-old/diffdisk x
prof lima2 docker colima-lima2 _lima/colima-lima2/disk x
prof default docker colima _lima/_disks/colima/datadisk '\0'
prof ctrd containerd colima-ctrd "" ""
prof odd docker colima-odd "" ""
t "ok clone $h/_lima/_disks/colima-raw/datadisk" "raw data disk (vz) is cloned"   colima_layout "$h" raw
t "ok clone $h/_lima/_disks/colima/datadisk" "default profile is instance colima" colima_layout "$h" default
t "ok copy its data disk is qcow2"   "qcow2 data disk (qemu) is copied"          colima_layout "$h" qcow
t "ok copy it has no separate"       "Colima 0.8 (diffdisk) is copied"           colima_layout "$h" old
t "ok copy it has no separate"       "Colima 0.8 on Lima 2 (disk) is copied"     colima_layout "$h" lima2
t "ok error Colima profile ctrd uses runtime containerd" "containerd refused"   colima_layout "$h" ctrd
t "ok error unknown Colima layout"   "unknown layout refused"                    colima_layout "$h" odd
t "ok error no Colima profile nope"  "missing profile refused"                   colima_layout "$h" nope
exit $fails
