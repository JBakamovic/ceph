#!/bin/bash
# Usage: msgr-prof.sh <build-dir> <outdir> <msg-bytes> <numjobs> <concurrency> <ios>
B=$1; o=$2; SZ=$3; J=$4; C=$5; N=$6
mkdir -p "$o"; cd "$B" || exit 1
export CEPH_LIB=$B/lib LD_LIBRARY_PATH=$B/lib
taskset -c 0-7 perf record -F 2000 -g -o "$o/server.data" -- ./bin/ceph_perf_msgr_server 127.0.0.1:41000 4 0 > "$o/server.out" 2>&1 &
P=$!; sleep 3
taskset -c 8-15 perf record -F 2000 -g -o "$o/client.data" -- ./bin/ceph_perf_msgr_client 127.0.0.1:41000 $J $C $N 0 $SZ > "$o/client.out" 2>&1
kill -INT $P; wait $P 2>/dev/null
grep 'Total op' "$o/client.out"
