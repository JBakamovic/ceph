#!/bin/bash
# Usage: msgr-srvprof.sh <label> <tp-threads> <server CEPH_ARGS> ; 16 jobs, 12500 msgs each
L=$1; TP=$2; A=$3; B=/home/dev/ceph/build-rel; o=/home/dev/perf-msgr/srvprofdw-$L; mkdir -p $o
cd $B; export CEPH_LIB=$B/lib LD_LIBRARY_PATH=$B/lib
CEPH_ARGS="$A" taskset -c 0-7 ./bin/ceph_perf_msgr_server 127.0.0.1:41000 $TP 0 > $o/server.out 2>&1 &
S=$!; sleep 2
perf record -F 299 --call-graph dwarf,32768 -p $S -o $o/server.data > /dev/null 2>&1 &
PR=$!
perf stat -x, -e cycles -p $S -o $o/server.stat > /dev/null 2>&1 &
PS=$!
taskset -c 8-15 ./bin/ceph_perf_msgr_client 127.0.0.1:41000 16 32 3000 0 4096 > $o/client.out 2>&1
kill -INT $PR $PS; wait $PR $PS 2>/dev/null; kill $S; wait $S 2>/dev/null
echo "$L $(grep -o 'run time [0-9]*' $o/client.out) cycles=$(awk -F, '$3=="cycles"{print $1}' $o/server.stat)"
