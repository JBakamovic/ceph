#!/bin/bash
# Messenger scaling sweep. Usage: msgr-sweep.sh <build-dir> <label> <server-tp-threads> <jobs...>
# Server pinned to CPUs 0-7, clients to 8-15; ~200k 4 KiB messages per point, 32 in flight per job.
B=$1; L=$2; TP=$3; shift 3
cd "$B" || exit 1; export CEPH_LIB=$B/lib LD_LIBRARY_PATH=$B/lib
out=/home/dev/perf-msgr/sweep-$L; mkdir -p $out
printf "%-10s %5s %9s %10s %10s %11s %11s %10s\n" label jobs msg/s srv_cores cli_cores srv_cyc/msg srv_csw/msg srv_ins/msg
for J in "$@"; do
  N=$((200000 / J))
  CEPH_ARGS="${SRV_ARGS:-}" taskset -c 0-7 ./bin/ceph_perf_msgr_server 127.0.0.1:41000 $TP 0 > $out/server-$J.out 2>&1 &
  S=$!; sleep 2
  perf stat -x, -e task-clock,cycles,instructions,context-switches -p $S -o $out/server-$J.stat &
  PS=$!
  CEPH_ARGS="${CLI_ARGS:-}" perf stat -x, -e task-clock -o $out/client-$J.stat -- taskset -c 8-15 ./bin/ceph_perf_msgr_client 127.0.0.1:41000 $J 32 $N 0 4096 > $out/client-$J.out 2>&1
  kill -INT $PS; wait $PS 2>/dev/null; kill $S; wait $S 2>/dev/null
  us=$(grep -oE 'run time [0-9]+' $out/client-$J.out | awk '{print $3}'); tot=$((N * J))
  cc=$(awk -F, '$3=="task-clock"{print $1}' $out/client-$J.stat)
  awk -F, -v cc=$cc -v us=$us -v n=$tot -v J=$J -v L=$L '$3=="task-clock"{t=$1} $3=="cycles"{c=$1} $3=="instructions"{i=$1} $3=="context-switches"{s=$1}
    END{printf "%-10s %5d %9.0f %10.2f %10.2f %11.0f %11.2f %10.0f\n", L, J, n/(us/1e6), t/1000/(us/1e6), cc/1000/(us/1e6), c/n, s/n, i/n}' $out/server-$J.stat
done
