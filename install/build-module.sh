#!/bin/bash
# Usage: build-module.sh <virtiofs-poll|krun-idle sources> <kernel release> <output .ko.zst>
# Compiles a guest module in a container (needs a running Docker), so that no VM needs a compiler.
set -euo pipefail
src=$(cd "$1" && pwd) kernel=$2 out=$3
tmp=$(mktemp -d "$(dirname "$out")/module.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
docker run --rm --platform linux/arm64 -v "$src:/src:ro" -v "$tmp:/out" ubuntu:24.04 bash -euc '
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq
  apt-get install -y -qq --no-install-recommends make gcc kmod zstd "linux-headers-$1" >/dev/null 2>&1
  cp -r /src /build
  dir=/build
  if [[ -e /src/prepare-source.sh ]]; then
    version=$(dpkg-query -W -f "\${Version}" "linux-headers-$1")
    grep -qx "IMPORTED=${version%%~*}" /src/prepare-source.sh ||
      { echo "error: the module sources are not those of kernel $version" >&2; exit 1; }
    # Not the Makefile of the module: it falls back to a build without krunfs.
    dir=/build/krunfs
  fi
  make -s -C "/lib/modules/$1/build" "M=$dir" modules
  strip --strip-debug "$dir"/*.ko
  modinfo "$dir"/*.ko | grep -E "vermagic|srcversion"
  zstd -q -19 "$dir"/*.ko -o /out/module.ko.zst
' _ "$kernel"
mv "$tmp/module.ko.zst" "$out"
