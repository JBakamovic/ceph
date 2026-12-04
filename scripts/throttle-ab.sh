#!/bin/bash
B=/home/dev/ceph/build-rel; S=/home/dev/hunt/msgr-sweep.sh
for r in 1 2 3; do
  SRV_ARGS="--ms_async_op_threads=6" $S $B msgr6 4 16 | tail -1
  SRV_ARGS="--ms_async_op_threads=6 --ms_dispatch_throttle_bytes=0" $S $B msgr6-nothr 4 16 | tail -1
done
echo THROTTLE AB DONE
