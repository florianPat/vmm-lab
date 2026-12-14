#!/usr/bin/env bash
# Usage: lat.sh <label> [iterations]
# Per-op virtio-fs latency in the krun guest (tools/lat.c) on lat/, after dropping the guest caches.
set -euo pipefail
lab=$(cd "$(dirname "$0")/.." && pwd)
export PATH=$lab/bin:$PATH
colima ssh -p krun -- sh -c "sudo sh -c 'echo 3 > /proc/sys/vm/drop_caches'; $lab/tools/lat-linux-arm64 $lab/lat ${2:-20000}" | tee "$lab/results/lat-$1.txt"
