#!/usr/bin/env bash
# Usage (in the krun guest, as root): round20-trace.sh setup|clear|show  -- per-opcode FUSE request counts, and the
# guest round trip (fuse_request_send -> fuse_request_end, µs) summed per opcode with ftrace hist triggers.
# The send/end match is keyed by request id and those entries never leave the map, so round trips are only
# recorded for the first 131072 requests after each clear.
T=/sys/kernel/tracing
send=$T/events/fuse/fuse_request_send/trigger end=$T/events/fuse/fuse_request_end/trigger lat=$T/events/synthetic/fuse_lat/trigger
count='hist:keys=opcode:vals=hitcount:size=256'
stamp='hist:keys=unique:ts0=common_timestamp.usecs:op0=opcode:size=131072'
match='hist:keys=unique:lat=common_timestamp.usecs-$ts0:op=$op0:onmatch(fuse.fuse_request_send).trace(fuse_lat,$lat,$op):size=131072'
sum='hist:keys=op:vals=hitcount,lat:size=256'
off() { echo "!$match" >> "$end"; echo "!$sum" >> "$lat"; echo "!$stamp" >> "$send"; echo "!$count" >> "$send"; }
on() { echo "$count" >> "$send"; echo "$stamp" >> "$send"; echo "$sum" >> "$lat"; echo "$match" >> "$end"; }
case $1 in
  setup) grep -q '^fuse_lat' $T/synthetic_events || echo 'fuse_lat u64 lat; unsigned int op' >> $T/synthetic_events; off 2>/dev/null; on ;;
  clear) off; on ;; # re-arming a hist trigger empties it
  show) # count <opcode> <n>; lat <opcode> <n> <sum_us>
    awk '/^\{ opcode:/ { gsub(/[{},]/, ""); print "count", $2, $4 }' $T/events/fuse/fuse_request_send/hist
    awk '/^\{ op:/ { gsub(/[{},]/, ""); print "lat", $2, $4, $6 }' $T/events/synthetic/fuse_lat/hist ;;
esac
