#!/usr/bin/env bash
# Usage: round20-wb.sh <label>  -- what a host reader sees of files a container writes on the bind mount (for the FUSE
# writeback cache, KRUN_FS_WRITEBACK=1, against the default): size and content of a file the container wrote and
# closed; of a log line appended through an fd the container keeps open (after 1 s and 5 s); of an mmap store before
# msync (3 s after starting the guest writer over ssh); mtime of a file the container appended to 2 s after creating
# it (host mtime - container mtime, s).
# CSV: label,wb_<check>,value
set -uo pipefail
lab=$(cd "$(dirname "$0")/.." && pwd)
label=$1 dir=$lab/inotify-test/r20wb
d() { docker --context colima-krun "$@"; }
rm -rf "$dir"; mkdir -p "$dir"
d rm -f r20-wb >/dev/null 2>&1
d run -d --name r20-wb -v "$dir:/t" vmm-bench sleep infinity >/dev/null
d exec r20-wb sh -c 'printf closed-write > /t/a'
echo "$label,wb_closed_write_seen,$([[ $(cat "$dir/a") == closed-write ]] && echo 1 || echo 0)"
d exec -d r20-wb sh -c 'exec 3>>/t/log; echo line1 >&3; sleep 30'
sleep 1; echo "$label,wb_open_fd_log_bytes_after_1s,$(stat -f %z "$dir/log")"
sleep 4; echo "$label,wb_open_fd_log_bytes_after_5s,$(stat -f %z "$dir/log")"
d exec r20-wb sh -c 'head -c 4096 /dev/zero > /t/m'
# vmm-bench has no python; the guest sees the bind mount at the host path through the same virtio-fs mount.
colima ssh -p krun -- python3 -c 'import mmap, sys, time; f = open(sys.argv[1], "r+b"); m = mmap.mmap(f.fileno(), 4096); m[0:6] = b"mmaped"; time.sleep(30)' "$dir/m" &
mm=$!
sleep 3; echo "$label,wb_mmap_store_seen_after_3s,$([[ $(head -c 6 "$dir/m") == mmaped ]] && echo 1 || echo 0)"
kill $mm 2>/dev/null
d exec r20-wb sh -c ': > /t/t; sleep 2; echo x >> /t/t'
echo "$label,wb_mtime_host_minus_guest_s,$(( $(stat -f %m "$dir/t") - $(d exec r20-wb stat -c %Y /t/t) ))"
d rm -f r20-wb >/dev/null
rm -rf "$dir"
