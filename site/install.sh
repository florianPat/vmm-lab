#!/bin/bash
# Usage: /bin/bash -c "$(curl -fsSL https://florianpat.github.io/vmm-lab/install.sh)"
# Options (after `--` with bash -c): --yes  do not ask    --dir DIR  folder for the app
# Installs or updates the ColimaUI app. Needs no administrator rights. The setup of the VM happens in the app.
set -euo pipefail

app=ColimaUI.app
api=${PACKLAMA_API:-https://api.github.com/repos/florianPat/colima-ui/releases/latest}

if [[ -t 1 ]]; then bold=$'\033[1m' reset=$'\033[0m'; else bold='' reset=''; fi
die() { echo "error: $*" >&2; exit 1; }
version_of() { plutil -extract CFBundleShortVersionString raw -o - "$1/Contents/Info.plist" 2>/dev/null; }

check_mac() {
  [[ $(uname -s) == Darwin && $(sysctl -n hw.optional.arm64 2>/dev/null) == 1 ]] || die "needs a Mac with Apple Silicon"
  local macos major minor
  macos=$(sw_vers -productVersion)
  IFS=. read -r major minor _ <<<"$macos"
  ((major > 27 || (major == 27 && ${minor:-0} >= 3))) || die "needs macOS 27.3 or newer, this Mac has $macos"
  ((EUID != 0)) || die "run it as yourself, not with sudo"
}

find_release() {
  curl -fsSL --retry 3 -o "$tmp/release.json" "$api" || die "GitHub does not answer, try again later"
  field() { plutil -extract "$1" raw -o - "$tmp/release.json"; }
  version=$(field tag_name) && version=${version#v}
  local i count
  count=$(field assets)
  for ((i = 0; i < count; i++)); do
    [[ $(field "assets.$i.name") == ColimaUI_*_aarch64.app.tar.gz ]] || continue
    url=$(field "assets.$i.browser_download_url")
    sha256=$(field "assets.$i.digest") && sha256=${sha256#sha256:}
    size=$(($(field "assets.$i.size") / 1000000))
    return
  done
  die "the latest release has no app for Apple Silicon"
}

choose_dir() {
  local d
  for d in /Applications "$HOME/Applications"; do
    if [[ -z $dir && -n $(version_of "$d/$app") ]]; then dir=$d; fi
  done
  if [[ -z $dir ]]; then
    if [[ -w /Applications && ! -e /Applications/$app ]]; then dir=/Applications; else dir=$HOME/Applications; fi
  fi
  installed=$(version_of "$dir/$app" || true)
  [[ ! -e $dir/$app || -n $installed ]] || die "$dir/$app exists but is not this app, move it away first"
  [[ ! -e $dir || -w $dir ]] || die "no write access to $dir, choose another folder with --dir"
}

main() {
  local yes='' answer
  dir='' installed=''
  while (($#)); do
    case $1 in
      --yes | -y) yes=1 ;;
      --dir) dir=${2:?--dir needs a folder}; shift ;;
      *) die "unknown option $1" ;;
    esac
    shift
  done
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  check_mac
  find_release
  choose_dir
  if [[ $installed == "$version" ]]; then echo "ColimaUI $version is already installed in $dir."; exit; fi

  local step="Put it into $dir"
  [[ -z $installed ]] || step="Replace version $installed in $dir"
  cat <<PLAN

${bold}Packlama: Docker for your Mac${reset}

This is what will happen:
  1. Download ColimaUI $version from GitHub ($size MB) and compare its checksum
  2. $step
  3. Open the app

This script needs no password and changes nothing else. The app then asks before it sets
up the VM, copies data or changes your docker command.

The app is not notarized by Apple. Files loaded with curl are not checked by Gatekeeper, so
macOS will not warn you. Source: https://github.com/florianPat/colima-ui

PLAN
  if [[ -z $yes ]]; then
    { : </dev/tty; } 2>/dev/null || die "no terminal to ask in, use --yes"
    read -r -p "Continue? [y/N] " answer </dev/tty
    [[ $answer == [yY]* ]] || { echo "Nothing was changed."; exit 1; }
  fi

  curl -fL --retry 3 --progress-bar -o "$tmp/app.tar.gz" "$url"
  echo "$sha256  $tmp/app.tar.gz" | shasum -a 256 -c - >/dev/null 2>&1 || die "the checksum of the download is wrong, nothing was changed"
  mkdir "$tmp/new"
  tar -xzf "$tmp/app.tar.gz" -C "$tmp/new"
  codesign --verify --deep --strict "$tmp/new/$app" || die "the app in the download is damaged, nothing was changed"
  if pgrep -f "^$dir/$app/Contents/MacOS/" >/dev/null; then die "ColimaUI is running, quit it and start again"; fi

  mkdir -p "$dir"
  [[ -z $installed ]] || mv "$dir/$app" "$tmp/old"
  mv "$tmp/new/$app" "$dir/$app" || { [[ -z $installed ]] || mv "$tmp/old" "$dir/$app"; die "could not write to $dir"; }
  echo "ColimaUI $version is in $dir."
  [[ -n ${PACKLAMA_NO_OPEN:-} ]] || open "$dir/$app"
}

main "$@"
