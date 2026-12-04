#!/bin/bash
S=/home/dev/hunt/rgw-sweep.sh; BIN=/home/dev/hunt/radosgw.nodelay
for r in 1 2; do
  RGW_ARGS="" FE_EXTRA="" $S r$r-tp512 $BIN 64 4 | tail -1
  RGW_ARGS="--rgw_thread_pool_size=8" FE_EXTRA="" $S r$r-tp8 $BIN 64 4 | tail -1
  RGW_ARGS="--rgw_thread_pool_size=4" FE_EXTRA="" $S r$r-tp4 $BIN 64 4 | tail -1
  RGW_ARGS="" FE_EXTRA="request_timeout_ms=0" $S r$r-tp512-noto $BIN 64 4 | tail -1
done
echo VARIANTS DONE
