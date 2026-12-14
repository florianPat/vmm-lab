#!/usr/bin/env bash
# Usage: round11-guest-dupes.sh  - do guest-side changes on a bind mount raise their inotify events exactly once?
# A watcher container logs events while a second container edits, creates, deletes and renames; the host
# must not echo them back (FSEvents IgnoreSelf), so the log must equal that of the same changes on the
# container's own tmpfs.
set -euo pipefail
. "$(cd "$(dirname "$0")" && pwd)/round11-lib.sh"
d=$lab/inotify-test/r11-dupes-$$
mkdir -p "$d"
w=r11-dupes-watch-$$
trap 'kdocker rm -f $w >/dev/null 2>&1 || true; rm -rf "$d"' EXIT
kdocker run -d --name $w -v "$d:/w" alpine:3 sh -c \
  "apk add -q inotify-tools >/dev/null 2>&1 && inotifywait -m -r -q -e modify,attrib,create,delete,moved_from,moved_to --format '%e %w%f' /w" >/dev/null
until kdocker logs $w 2>&1 | grep -q . || kdocker exec $w pgrep inotifywait >/dev/null 2>&1; do sleep 0.2; done
sleep 1
changes='echo a > /w/f1; sleep 0.3; echo b >> /w/f1; sleep 0.3; rm /w/f1; sleep 0.3
  mkdir /w/d1; sleep 0.3; echo c > /w/d1/f2; sleep 0.3; mv /w/d1/f2 /w/d1/f3; sleep 0.3; chmod 600 /w/d1/f3'
kdocker run --rm --name r11-dupes-write-$$ -v "$d:/w" alpine:3 sh -c "$changes"
sleep 1
log=$(kdocker logs $w 2>&1)
want=$(kdocker run --rm --name r11-dupes-ref-$$ --tmpfs /w alpine:3 sh -c "apk add -q inotify-tools >/dev/null 2>&1
  inotifywait -m -r -q -e modify,attrib,create,delete,moved_from,moved_to --format '%e %w%f' /w & sleep 1; $changes; sleep 1; kill \$!")
diff <(echo "$want") <(echo "$log") && echo "bind mount log equals tmpfs log ($(echo "$log" | wc -l | tr -d ' ') events)"
