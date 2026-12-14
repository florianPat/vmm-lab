#!/usr/bin/env bash
# Item 3: every kernel parameter variant once, then the original grub file back (restore runs on any exit).
here=$(cd "$(dirname "$0")" && pwd)
trap '"$here/round7-cmdline.sh" restore restore' EXIT
"$here/round7-cmdline.sh" mitoff "mitigations=off"
"$here/round7-cmdline.sh" aa0 "apparmor=0"
"$here/round7-cmdline.sh" audit0 "audit=0"
"$here/round7-cmdline.sh" all3 "mitigations=off apparmor=0 audit=0"
"$here/round7-cmdline.sh" all3hard "mitigations=off apparmor=0 audit=0 init_on_alloc=0 randomize_kstack_offset=off"
