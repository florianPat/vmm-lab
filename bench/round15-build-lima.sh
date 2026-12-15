#!/bin/bash
# Rebuild the lab Lima tree (limactl, krunkit driver, aarch64 guest agent) with the version string of HEAD.
set -euo pipefail
lab=$(cd "$(dirname "$0")/.." && pwd)
make -C "$lab/lima" VERSION="$(git -C "$lab/lima" describe --match 'v[0-9]*' --tags --always HEAD)" ADDITIONAL_DRIVERS=krunkit \
  limactl _output/share/lima/lima-guestagent.Linux-aarch64.gz additional-drivers >/dev/null
# The guest agent target unpacks the other architectures' agents; pack them again so the tree stays as it was.
for f in "$lab"/lima/_output/share/lima/lima-guestagent.*; do [[ $f == *.gz ]] || gzip -nf "$f"; done
