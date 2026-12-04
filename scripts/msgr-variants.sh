#!/bin/bash
B=/home/dev/ceph/build-rel; S=/home/dev/hunt/msgr-sweep.sh
SRV_ARGS="" $S $B base 4 16 | head -1
for v in "base:4:" "tp8:8:" "msgr6:4:--ms_async_op_threads=6" "tp8+msgr6:8:--ms_async_op_threads=6" "cli-msgr1:4:"; do
  IFS=: read L TP A <<< "$v"
  CA=""; [ "$L" = cli-msgr1 ] && CA="--ms_async_op_threads=1"
  SRV_ARGS="$A" CLI_ARGS="$CA" $S $B $L $TP 16 | tail -1
done
