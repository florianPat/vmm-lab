#!/usr/bin/env bash
# Usage: round16-blk-lib.sh <dir>  -- builds the checked-out libkrun (blk,net, as the install bundle) and puts a signed
# test dylib with the Homebrew install name into <dir> for KRUN_LAB_LIB_DIR. The installed lib/ is not touched.
set -euo pipefail
lab=$(cd "$(dirname "$0")/.." && pwd)
dir=$1
export LIBCLANG_PATH=/Library/Developer/CommandLineTools/usr/lib DYLD_FALLBACK_LIBRARY_PATH=/Library/Developer/CommandLineTools/usr/lib
(cd "$lab/libkrun" && cargo build -q --release -p libkrun --no-default-features --features blk,net)
mkdir -p "$dir"
cp "$lab/libkrun/target/release/libkrun.dylib" "$dir/libkrun.1.dylib"
install_name_tool -id /opt/homebrew/opt/libkrun/lib/libkrun.1.dylib "$dir/libkrun.1.dylib" 2>/dev/null
codesign -f -s - "$dir/libkrun.1.dylib" 2>/dev/null
echo "$(cd "$lab/libkrun" && git rev-parse --short HEAD)$(cd "$lab/libkrun" && git diff --quiet || echo -dirty) $(shasum -a 256 "$dir/libkrun.1.dylib" | cut -c1-8)" | tee "$dir/BUILD"
