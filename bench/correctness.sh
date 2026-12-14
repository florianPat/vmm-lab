#!/usr/bin/env bash
# Usage: correctness.sh  -- guest/host coherence checks on the virtio-fs share of the krun VM
set -uo pipefail
lab=$(cd "$(dirname "$0")/.." && pwd)
export PATH=$lab/bin:$PATH
d=$lab/ctest
g() { colima ssh -p krun -- bash -c "$1"; }
ok() { printf '%-44s %s\n' "$1" "$2"; }
rm -rf "$d"; mkdir -p "$d/dir"; echo one > "$d/f"; g "ls $d/dir >/dev/null; cat $d/f >/dev/null"

touch "$d/dir/host-new"
r=$(g "s=\$(date +%s%N); until [ -e $d/dir/host-new ]; do sleep 0.05; done; echo \$(( (\$(date +%s%N)-s)/1000000 ))ms")
ok "host-created file visible in guest" "$r"

r=$(g "touch -d '2020-01-02 03:04:05' $d/dir && stat -c %y $d/dir | cut -c1-19")
ok "touch -d on dir (guest)" "$r / host $(stat -f %Sm -t '%Y-%m-%d %H:%M:%S' "$d/dir")"

g "mkdir $d/g1 && echo x > $d/g1/a && mv $d/g1 $d/g2 && rm -rf $d/g2/../g2"
ok "mkdir/rename/rm -rf in guest" "$([ ! -e "$d/g1" ] && [ ! -e "$d/g2" ] && echo ok || echo FAIL)"

g "printf ab > $d/t && printf cd >> $d/t && truncate -s 3 $d/t"
ok "append + truncate in guest" "$(cat "$d/t") (want abc)"

r=$(g "cat $d/f; sleep 0.2")
printf 'two\n' > "$d/f.new" && mv "$d/f.new" "$d/f"
r=$(g "s=\$(date +%s%N); until [ \"\$(cat $d/f 2>/dev/null)\" = two ]; do sleep 0.05; [ \$(( (\$(date +%s%N)-s)/1000000000 )) -ge 10 ] && break; done; echo \$(cat $d/f) after \$(( (\$(date +%s%N)-s)/1000000 ))ms")
ok "host atomic replace (rename over) seen" "$r"

g "cat $d/f >/dev/null"
printf 'three-longer\n' > "$d/f"
r=$(g "s=\$(date +%s%N); until [ \"\$(cat $d/f)\" = three-longer ]; do sleep 0.05; [ \$(( (\$(date +%s%N)-s)/1000000000 )) -ge 10 ] && break; done; echo \$(cat $d/f) after \$(( (\$(date +%s%N)-s)/1000000 ))ms")
ok "host in-place rewrite seen" "$r"

g "ls $d/dir >/dev/null"
rm -rf "$d/dir" && mkdir "$d/dir" && touch "$d/dir/recreated"
r=$(g "s=\$(date +%s%N); until ls $d/dir 2>/dev/null | grep -q recreated; do sleep 0.05; [ \$(( (\$(date +%s%N)-s)/1000000000 )) -ge 70 ] && break; done; echo \$(( (\$(date +%s%N)-s)/1000000 ))ms")
ok "dir rm -rf + recreate on host seen" "$r"

g "cat $d/dir/recreated >/dev/null"; rm "$d/dir/recreated"
r=$(g "cat $d/dir/recreated 2>&1 | head -1")
ok "read of host-deleted file" "${r:-<empty read>}"

hc=$(find "$lab/corpus/cms" | wc -l | tr -d ' '); gc=$(g "find $lab/corpus/cms | wc -l")
ok "find count host/guest" "$hc / $gc"
rm -rf "$d"
