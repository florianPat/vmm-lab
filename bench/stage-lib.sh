#!/usr/bin/env bash
# Copies the current libkrun release build to lib/ so restart-krun.sh lab loads it.
set -euo pipefail
lab=$(cd "$(dirname "$0")/.." && pwd)
src=$lab/libkrun/target/release/libkrun.dylib
cp "$src" "$lab/lib/libkrun.1.dylib"
install_name_tool -id /opt/homebrew/opt/libkrun/lib/libkrun.1.dylib "$lab/lib/libkrun.1.dylib"
codesign -f -s - "$lab/lib/libkrun.1.dylib"
echo "staged $(basename "$src") from $(git -C "$lab/libkrun" rev-parse --abbrev-ref HEAD)@$(git -C "$lab/libkrun" rev-parse --short HEAD)"
