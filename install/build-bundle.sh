#!/bin/bash
# Usage: [NAME=krun-lab-<version>] build-bundle.sh
# Builds the lab stack from the pinned commits of the lab repositories into dist/<NAME>/ and
# dist/<NAME>.tar.gz; release.sh does that for a release. Builds from `git archive` of each commit, so local changes are never shipped.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
lab=$(cd "$here/.." && pwd)
name=${NAME:-krun-lab-$(date +%Y%m%d)}
build=$here/build
out=$here/dist/$name

LIBKRUN=8f815126 KRUNKIT=a096d4aa COLIMA=916f5f5 LIMA=6eebdd99 MODULE=1f08b1a AGENT=a2dadad
repos=(
  "libkrun lab/round42 $LIBKRUN"
  "krunkit v1.3.2 $KRUNKIT"
  "colima lab/round41 $COLIMA"
  "lima lab/round41 $LIMA"
  "guest/virtiofs-poll main $MODULE"
  "guest/notify-agent main $AGENT"
)
# The guest kernel the module is tested with; install.sh reads it from MANIFEST.
KERNEL=7.0.0-56-generic

for r in "${repos[@]}"; do
  read -r repo branch commit <<<"$r"
  tip=$(git -C "$lab/$repo" rev-parse --verify --quiet "$branch^{commit}") ||
    { echo "error: $repo has no branch $branch" >&2; exit 1; }
  [[ $tip == "$commit"* ]] ||
    { echo "error: $repo $branch is at ${tip:0:10}, expected $commit" >&2; exit 1; }
done

export_tree() { # <repo> <commit> <dir>
  rm -rf "$3" && mkdir -p "$3"
  git -C "$lab/$1" archive "$2" | tar -x -C "$3"
}

rm -rf "$out" && mkdir -p "$out/payload"/{bin,libexec,lib,guest} "$build"
p=$out/payload
# Keep the build machine's paths (user name) out of the binaries.
export GOFLAGS=-trimpath

echo "== colima"
export_tree colima $COLIMA "$build/colima"
ver=$(git -C "$lab/colima" describe --tags --always $COLIMA)
rev=$(git -C "$lab/colima" rev-parse $COLIMA)
(cd "$build/colima" && go build -ldflags "-X github.com/abiosoft/colima/config.appVersion=$ver -X github.com/abiosoft/colima/config.revision=$rev" \
  -o "$p/libexec/colima-bin" ./cmd/colima)
codesign -f -s - "$p/libexec/colima-bin"

echo "== lima"
export_tree lima $LIMA "$build/lima"
ver=$(git -C "$lab/lima" describe --match 'v[0-9]*' --tags --always $LIMA)
make -C "$build/lima" VERSION="$ver" ADDITIONAL_DRIVERS=krunkit \
  limactl _output/share/lima/lima-guestagent.Linux-aarch64.gz additional-drivers default_template >/dev/null
mkdir -p "$p/lima/bin" "$p/lima/libexec/lima" "$p/lima/share/lima/templates"
cp "$build/lima/_output/bin/limactl" "$p/lima/bin/"
# Colima refuses to start without a `lima` command, though it only runs limactl.
install -m 0755 "$build/lima/cmd/lima" "$p/lima/bin/"
cp "$build/lima/_output/libexec/lima/lima-driver-krunkit" "$p/lima/libexec/lima/"
cp "$build/lima/_output/share/lima/lima-guestagent.Linux-aarch64.gz" "$p/lima/share/lima/"
cp "$build/lima/_output/share/lima/templates/default.yaml" "$p/lima/share/lima/templates/"

echo "== libkrun"
export_tree libkrun $LIBKRUN "$build/libkrun"
(cd "$build/libkrun" &&
  LIBCLANG_PATH=/Library/Developer/CommandLineTools/usr/lib DYLD_FALLBACK_LIBRARY_PATH=/Library/Developer/CommandLineTools/usr/lib \
  RUSTFLAGS="--remap-path-prefix=$HOME=~" CARGO_TARGET_DIR="$build/target-libkrun" \
  cargo build -q --release -p libkrun --no-default-features --features blk,net)
cp "$build/target-libkrun/release/libkrun.dylib" "$p/lib/libkrun.1.dylib"
install_name_tool -id @rpath/libkrun.1.dylib "$p/lib/libkrun.1.dylib"
codesign -f -s - "$p/lib/libkrun.1.dylib"

echo "== krunkit"
export_tree krunkit $KRUNKIT "$build/krunkit"
# krunkit's build.rs links against $PREFIX/lib/libkrun.dylib.
mkdir -p "$build/krunkit-prefix/lib"
ln -sf "$p/lib/libkrun.1.dylib" "$build/krunkit-prefix/lib/libkrun.dylib"
(cd "$build/krunkit" &&
  PREFIX="$build/krunkit-prefix" CARGO_TARGET_DIR="$build/target-krunkit" \
  RUSTFLAGS="--remap-path-prefix=$HOME=~ -C link-arg=-Wl,-rpath,@executable_path/../lib" \
  cargo build -q --release --locked)
cp "$build/target-krunkit/release/krunkit" "$p/libexec/krunkit-bin.new"
codesign -f -s - --entitlements "$here/files/krunkit.entitlements" "$p/libexec/krunkit-bin.new"
mv "$p/libexec/krunkit-bin.new" "$p/libexec/krunkit-bin"
# Lima passes no firmware path, so krunkit loads it from share/krunkit beside the directory it runs from.
mkdir -p "$p/share/krunkit"
cp "$build/krunkit/edk2/KRUN_EFI.silent.fd" "$p/share/krunkit/"

echo "== guest"
export_tree guest/virtiofs-poll $MODULE "$p/guest/virtiofs-poll"
ko=$build/virtiofs-$MODULE-$KERNEL.ko.zst
[[ -e $ko ]] || "$here/build-module.sh" "$p/guest/virtiofs-poll" "$KERNEL" "$ko"
mkdir -p "$p/guest/modules/$KERNEL"
cp "$ko" "$p/guest/modules/$KERNEL/virtiofs.ko.zst"
cp -R "$lab/guest/krun-idle" "$p/guest/krun-idle"
ko=$build/krun_idle-$(cat "$lab/guest/krun-idle"/* | shasum | cut -c1-8)-$KERNEL.ko.zst
[[ -e $ko ]] || "$here/build-module.sh" "$p/guest/krun-idle" "$KERNEL" "$ko"
cp "$ko" "$p/guest/modules/$KERNEL/krun_idle.ko.zst"
export_tree guest/notify-agent $AGENT "$p/guest/notify-agent"
(cd "$here/files/krun-runc" && CGO_ENABLED=0 GOOS=linux GOARCH=arm64 go build -ldflags '-s -w' -o "$p/guest/krun-runc" .)
cp "$here/files/krun-runc/ssh_known_hosts" "$here/files/docker-packages" "$p/guest/"

echo "== licences"
mkdir -p "$p/licenses"
"$here/collect-licenses.py" "$build" "$p/licenses"
cp "$here/files/licenses/"* "$p/licenses/"
cp "$lab/LICENSE" "$p/licenses/packlama.txt"

install -m 0755 "$here/files/krun-colima" "$here/files/krun-migrate" "$here/files/krun-netcheck" "$here/files/krun-debug" "$here/files/krun-files" "$here/files/krun-volumes" \
  "$here/files/krun-configure" "$here/files/krun-unconfigure" "$here/files/krun-autostart" "$here/files/krun-ui" "$here/files/krun-docker-tools" "$here/files/krun-ssh-agent" "$here/files/krun-disk-sync" "$p/bin/"
install -m 0755 "$here/files/krunkit" "$here/files/colima" "$p/libexec/"
install -m 0755 "$here/files/provision.sh" "$p/guest/"
install -m 0755 "$here/install.sh" "$here/uninstall.sh" "$out/"
cp "$here/README.md" "$out/"
cp "$lab/README.md" "$out/lab-notes.md"

{
  echo "bundle $name"
  echo "built $(date -u +%Y-%m-%dT%H:%M:%SZ) on $(sw_vers -productName) $(sw_vers -productVersion) $(uname -m)"
  echo "kernel $KERNEL"
  for r in "${repos[@]}"; do
    read -r repo branch commit <<<"$r"
    echo "repo $repo $branch $(git -C "$lab/$repo" rev-parse "$commit")"
  done
  echo
  (cd "$out" && find . -type f ! -name MANIFEST | sort | sed 's|^\./||' | while read -r f; do shasum -a 256 "$f"; done)
} >"$out/MANIFEST"

COPYFILE_DISABLE=1 tar --no-xattrs --no-mac-metadata --uid 0 --gid 0 --uname root --gname wheel -C "$here/dist" -czf "$here/dist/$name.tar.gz" "$name"
echo "built $here/dist/$name.tar.gz ($(du -h "$here/dist/$name.tar.gz" | cut -f1))"
