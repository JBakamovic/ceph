#!/bin/bash
# Usage: msgr-bench.sh <build-dir> <label> <msg-bytes> <numjobs> <concurrency> <ios>
B=$1; L=$2; SZ=$3; J=$4; C=$5; N=$6
out=/home/dev/perf-msgr/$L; mkdir -p "$out"
cd "$B" || exit 1
export CEPH_LIB=$B/lib LD_LIBRARY_PATH=$B/lib
taskset -c 0-7 ./bin/ceph_perf_msgr_server 127.0.0.1:41000 4 0 > "$out/server.out" 2>&1 &
S=$!; sleep 2
perf stat -x, -e task-clock,cycles,instructions -o "$out/client.stat" -- \
  taskset -c 8-15 ./bin/ceph_perf_msgr_client 127.0.0.1:41000 $J $C $N 0 $SZ > "$out/client.out" 2>&1
kill $S; wait $S 2>/dev/null
echo "$L: $(grep -iE 'total|cost|ms' "$out/client.out" | tail -2 | tr '\n' ' ')"
awk -F, '{printf "  %s=%s", $3, $1} END{print ""}' "$out/client.stat" | sed 's/  #.*//'
