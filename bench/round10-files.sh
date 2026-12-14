#!/usr/bin/env bash
# Usage: round10-files.sh <docker-context>
# Ownership and mode on the host of files created in a container, chmod round trip, symlinks both ways,
# case-insensitive name collisions, bind mounts outside $HOME.
set -uo pipefail
ctx=$1
lab=$(cd "$(dirname "$0")/.." && pwd)
d=$lab/inotify-test/r10-files-$$
mkdir -p "$d"
trap 'rm -rf "$d"' EXIT
st() { stat -f '%Su:%Sg %Sp' "$@" 2>&1; }
run() { docker --context "$ctx" run --rm -v "$d:/w" "$@"; }

run alpine:3 sh -c 'echo r > /w/root.txt; mkdir /w/rootdir; umask 022; touch /w/root-umask.txt'
run --user 1000:1000 alpine:3 sh -c 'echo u > /w/user.txt; mkdir /w/userdir'
run --user 33:33 alpine:3 sh -c 'echo w > /w/www.txt' 2>&1 | head -2
for f in root.txt rootdir user.txt userdir www.txt; do echo "host $f: $(st "$d/$f")"; done
echo "in container, numeric:"; run alpine:3 ls -ln /w | tail -n +2

echo h > "$d/hostfile.txt"
echo "host file seen in container: $(run alpine:3 stat -c '%u:%g %A' /w/hostfile.txt)"
echo "root writes host file: $(run alpine:3 sh -c 'echo x >> /w/hostfile.txt && echo ok' 2>&1)"
echo "uid 1000 writes host file: $(run --user 1000 alpine:3 sh -c 'echo x >> /w/hostfile.txt && echo ok' 2>&1)"
echo "uid 1000 chowns: $(run --user 1000 alpine:3 sh -c 'chown 0 /w/user.txt && echo ok' 2>&1)"
echo "root chowns to 33: $(run alpine:3 sh -c 'chown 33:33 /w/root.txt && stat -c %u:%g /w/root.txt' 2>&1), host $(st "$d/root.txt")"

run alpine:3 sh -c 'chmod +x /w/user.txt'
echo "chmod +x in container -> host: $(st "$d/user.txt")"
chmod 600 "$d/hostfile.txt"
echo "chmod 600 on host -> container: $(run alpine:3 stat -c %A /w/hostfile.txt)"

run alpine:3 sh -c 'ln -s user.txt /w/link-from-container; ln -s /etc/hostname /w/abs-link'
ln -s hostfile.txt "$d/link-from-host"
echo "container symlink on host: $(readlink "$d/link-from-container"), cat: $(cat "$d/link-from-container" 2>&1)"
echo "absolute container symlink on host: $(readlink "$d/abs-link")"
echo "host symlink in container: $(run alpine:3 sh -c 'readlink /w/link-from-host; cat /w/link-from-host' | tr '\n' ' ')"
echo "hard link in container: $(run alpine:3 sh -c 'ln /w/user.txt /w/hard.txt && stat -c %h /w/user.txt' 2>&1)"

echo "case: $(run alpine:3 sh -c 'echo lower > /w/case.txt; echo upper > /w/CASE.txt; ls /w | grep -i "^case" | tr "\n" " "; echo "| case.txt=$(cat /w/case.txt)"' 2>&1)"
echo "case on host: $(ls "$d" | grep -i '^case' | tr '\n' ' ')"
echo "case dir rename: $(run alpine:3 sh -c 'mkdir /w/Dir && mv /w/Dir /w/dir && ls -d /w/dir /w/Dir 2>&1 | tr "\n" " "' 2>&1)"

for p in /tmp /private/tmp /Volumes "$TMPDIR"; do
  m=$(mktemp -d "${p%/}/r10-mnt.XXXX" 2>/dev/null) || { echo "outside \$HOME $p: cannot create test dir"; continue; }
  echo hi >"$m/f"
  echo "outside \$HOME $p: $(docker --context "$ctx" run --rm -v "$m:/m" alpine:3 sh -c 'cat /m/f 2>&1 || ls -la /m' 2>&1 | tr '\n' ' ')"
  rm -rf "$m"
done
