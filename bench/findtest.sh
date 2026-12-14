#!/usr/bin/env bash
# Usage: findtest.sh  -- cold and warm find over the corpus in the krun guest (no container)
lab=$(cd "$(dirname "$0")/.." && pwd)
export PATH=$lab/bin:$PATH
colima ssh -p krun -- bash -c "sudo sh -c 'echo 3 > /proc/sys/vm/drop_caches'; for w in cold warm; do s=\$(date +%s.%N); find $lab/corpus/cms -type f -printf '%s\n' >/dev/null; e=\$(date +%s.%N); awk -v s=\$s -v e=\$e -v w=\$w 'BEGIN{printf \"find_%s %.2f\\n\", w, e-s}'; done"
