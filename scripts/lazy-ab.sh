#!/bin/bash
S=/home/dev/hunt/rgw-sweep.sh
for r in 1 2; do
  for v in nodelay lazy; do
    RGW_ARGS="" FE_EXTRA="tcp_nodelay=1" $S r$r-$v-tp128 /home/dev/hunt/radosgw.$v 64 4 | tail -1
    RGW_ARGS="--rgw_thread_pool_size=8" FE_EXTRA="tcp_nodelay=1" $S r$r-$v-tp8 /home/dev/hunt/radosgw.$v 64 4 | tail -1
  done
done
echo LAZY AB DONE
