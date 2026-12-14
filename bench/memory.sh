#!/usr/bin/env bash
# Usage: memory.sh <docker-context> <label> <host-pid-of-vm-process>
# Host footprint of the VM process before, while and after a container holds 3 GiB of random data. CSV: label,phase,rss_mib
set -euo pipefail
. "$(dirname "$0")/app.sh"
ctx=$1 label=$2 pid=$3
rss() { echo "$label,$1,$(footprint -p "$pid" 2>/dev/null | grep -oE "Footprint: [0-9]+ [KMG]B" | head -1)"; }
rss before
docker --context "$ctx" exec -d "$APP-php-1" php -n -d memory_limit=-1 -r '$a=[]; for($i=0;$i<12;$i++){$a[]=random_bytes(256*1024*1024);} sleep(20);'
sleep 15
rss holding_3g
sleep 10
rss freed_0s
sleep 30
rss freed_30s
sleep 60
rss freed_90s
