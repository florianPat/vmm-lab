#!/usr/bin/env bash
# Usage: round11-module.sh  - builds guest/virtiofs-poll (working tree) with DKMS in the krun guest; load it with a VM restart.
set -euo pipefail
. "$(cd "$(dirname "$0")" && pwd)/round11-lib.sh"
kssh sudo bash -c "set -e; cd '$lab/guest/virtiofs-poll'
dkms remove virtiofs-poll/1 --all >/dev/null 2>&1 || true
rm -rf /usr/src/virtiofs-poll-1 && mkdir -p /usr/src/virtiofs-poll-1
cp -r Kbuild Makefile dkms.conf prepare-source.sh virtio_fs.c *.h patches /usr/src/virtiofs-poll-1/
dkms install virtiofs-poll/1 -k 7.0.0-44-generic >/tmp/dkms.log 2>&1 || { tail -30 /tmp/dkms.log; find /var/lib/dkms/virtiofs-poll -name make.log -exec tail -40 {} +; exit 1; }
find /var/lib/dkms/virtiofs-poll -name make.log -exec grep -iE 'warning|error' {} + | grep -v 'compiler differs|pahole' || true
dkms status virtiofs-poll"
