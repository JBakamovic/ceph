#!/bin/bash
# Profile the running RGW under the random-GET load. Usage: rgw-prof.sh <label> [dwarf]
L=$1; B=/home/dev/ceph/build-rel; export CEPH_CONF=/home/dev/osd-scale/ceph.conf; o=/home/dev/osd-scale/rgwprof-$L; rm -rf $o; mkdir -p $o
P=$(for p in $(pgrep -f -- "-c $CEPH_CONF -n client.admin --rgw_frontends"); do case "$(cat /proc/$p/comm 2>/dev/null)" in radosgw*) echo $p;; esac; done)
taskset -c 12-15 wrk -t4 -c64 -d20s -s /home/dev/hunt/rand-get.lua http://localhost:8300 > $o/wrk.out 2>&1 &
W=$!; sleep 4
if [ -n "${2:-}" ]; then REC="-F 199 --call-graph dwarf,32768"; T=6; else REC="-F 999 -g"; T=10; fi
perf record $REC -p $P -o $o/rgw.data -- sleep $T > /dev/null 2>&1
wait $W; echo "$L $(grep Requests/sec $o/wrk.out)"
