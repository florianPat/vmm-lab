#!/bin/bash
# Usage: uninstall.sh [--profile NAME] [--yes]
# Deletes the Colima profile (default: krun) of the krun lab stack with its docker context, and ~/.krun-lab once no
# other profile is left in it. Never touches Homebrew, Docker Desktop or profiles of other Colima installations.
set -euo pipefail
prefix=$HOME/.krun-lab
profile=krun yes=false

die() { echo "error: $*" >&2; exit 1; }

while (($#)); do
  case $1 in
    --profile) profile=${2:?--profile needs a name}; shift 2 ;;
    --yes | -y) yes=true; shift ;;
    -h | --help) sed -n '2,4s/^# \{0,1\}//p' "$0"; exit 0 ;;
    *) die "unknown option $1 (see --help)" ;;
  esac
done

kc=$prefix/bin/krun-colima
ctx=colima-$profile
sock=$prefix/home/$profile/docker.sock
[[ -x $kc ]] || die "nothing installed in $prefix"

if ! $yes; then
  read -r -p "Delete the profile $profile (VM, containers, images, volumes) and its docker context? [y/N] " a
  [[ $a == [yY]* ]] || exit 1
fi

ours() { [[ $(docker context inspect "$ctx" --format '{{.Endpoints.docker.Host}}' 2>/dev/null) == "unix://$sock" ]]; }
if ours && [[ $(docker context show 2>/dev/null) == "$ctx" ]]; then
  prev=$(cat "$prefix/home/$profile/previous-context" 2>/dev/null || true)
  docker context use "${prev:-desktop-linux}" >/dev/null 2>&1 || docker context use desktop-linux >/dev/null 2>&1 ||
    docker context use default >/dev/null
  echo "docker context switched to $(docker context show)"
fi
if [[ -x $prefix/bin/krun-files ]]; then
  "$prefix/bin/krun-files" -p "$profile" unmount || die "unmount the krun-files shares first: $prefix/files/$profile"
fi
if mount | grep -qF " on $prefix/files/$profile/"; then die "still mounted: $prefix/files/$profile"; fi
"$prefix/bin/krun-autostart" off -p "$profile" 2>/dev/null || true
if [[ -d $prefix/home/$profile ]]; then
  "$kc" delete -p "$profile" --force --data
fi
rm -rf "$prefix/files/$profile" "$prefix/files/.$profile.secret"
# Colima removes the context on stop and delete; this catches a context left behind by a crash.
if ours; then docker context rm -f "$ctx" >/dev/null; fi

others=$(find "$prefix/home" -mindepth 1 -maxdepth 1 -type d ! -name '_*' ! -name "$profile" -exec basename {} \; 2>/dev/null || true)
if [[ -n $others ]]; then
  echo "kept $prefix, it still has the profiles: $others"
else
  rm -rf "$prefix"
  echo "removed $prefix"
fi
