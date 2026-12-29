#!/bin/bash
# Usage: uninstall.sh [--profile NAME] [--yes | --dry-run] [--keep-tools]
# Deletes the Colima profile (default: krun) of the krun lab stack with its docker context, and ~/.krun-lab once no
# other profile is left in it. Then the docker tools go too that the setup installed with Homebrew, unless --keep-tools.
# Never touches other Homebrew packages, Docker Desktop or other Colima installations.
# --dry-run only lists what would be deleted.
set -euo pipefail
prefix=$HOME/.krun-lab
profile=krun yes=false dry=false tools=true

die() { echo "error: $*" >&2; exit 1; }

while (($#)); do
  case $1 in
    --profile) profile=${2:?--profile needs a name}; shift 2 ;;
    --yes | -y) yes=true; shift ;;
    --dry-run) dry=true; shift ;;
    --keep-tools) tools=false; shift ;;
    -h | --help) sed -n '2,6s/^# \{0,1\}//p' "$0"; exit 0 ;;
    *) die "unknown option $1 (see --help)" ;;
  esac
done

kc=$prefix/bin/krun-colima
ctx=colima-$profile
sock=$prefix/home/$profile/docker.sock
[[ -x $kc ]] || die "nothing installed in $prefix"
others=$(find "$prefix/home" -mindepth 1 -maxdepth 1 -type d ! -name '_*' ! -name "$profile" -exec basename {} \; 2>/dev/null || true)
[[ -z $others && -x $prefix/bin/krun-docker-tools ]] || tools=false

list() { # <title>, names on stdin
  local names
  names=$(sort -u | sed 's/^/  /')
  [[ -z $names ]] || printf '%s (%s):\n%s\n' "$1" "$(wc -l <<<"$names" | tr -d ' ')" "$names"
}
if $dry || ! $yes; then
  echo "This deletes the profile $profile with everything in its VM."
  if docker -H "unix://$sock" info >/dev/null 2>&1; then
    d() { docker -H "unix://$sock" "$@"; }
    d volume ls -q | { grep -vE '^[0-9a-f]{64}$' || true; } | list "volumes"
    d ps -a --format '{{.Names}}' | list "containers"
    d image ls --format '{{.Repository}}:{{.Tag}}' | { grep -v '<none>' || true; } | list "images"
    cat <<MSG
To keep data, copy it to another Docker first, for example to a running Docker Desktop:
  $prefix/bin/krun-migrate --from $ctx --to desktop --images --dry-run   # then without --dry-run
Volumes that exist there already are skipped. --force replaces them with the ones from $profile.
MSG
  else
    echo "The VM is not running, so its volumes cannot be listed. To see them: $kc start -p $profile"
  fi
  if $tools; then "$prefix/bin/krun-docker-tools" --added | list "Homebrew packages"; fi
fi
$dry && exit 0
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

if [[ -n $others ]]; then
  echo "kept $prefix, it still has the profiles: $others"
else
  if $tools; then "$prefix/bin/krun-docker-tools" --undo || echo "note  the docker tools could not be removed completely"; fi
  rm -rf "$prefix"
  echo "removed $prefix"
fi
