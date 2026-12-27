#!/usr/bin/env bash
# Usage: round28-boot.sh A|B   restart the throw-away profile ktest of ~/.krtest (a copy of the installed release
# without home/) with ~/.krtest/libA.dylib or libB.dylib, then start the containers of round28-http.sh.
T=$HOME/.krtest; kc=$T/bin/krun-colima
$kc stop -p ktest >$T/sw.log 2>&1; cp $T/lib$1.dylib $T/lib/n.dylib && mv $T/lib/n.dylib $T/lib/libkrun.1.dylib
perl -MPOSIX -e 'fork and exit; POSIX::setsid(); exec @ARGV' bash -c "$kc start -p ktest >>$T/sw.log 2>&1; echo UPDONE >>$T/sw.log"
for i in $(seq 100); do grep -q UPDONE $T/sw.log && break; sleep 0.5; done
docker --context colima-ktest info >/dev/null || exit 1
docker --context colima-ktest start r28php r28apache >/dev/null; echo "lib $1 up"
