#!/bin/bash
# Profile OSD random reads with OSD pinned to K cores, 16 clients. Usage: osd-prof-rand.sh <label> <K> [dwarf]
L=$1; K=$2; DW=${3:-}; B=/home/dev/ceph/build-rel; cd $B; export CEPH_CONF=/home/dev/osd-scale/ceph.conf
C="timeout 120 bin/ceph"; o=/home/dev/osd-scale/rprof-$L; rm -rf $o; mkdir -p $o
P=$(for p in $(pgrep -f -- '-c /home/dev/osd-scale/ceph.conf'); do case "$(cat /proc/$p/comm 2>/dev/null)" in ceph-osd*) echo $p;; esac; done)
taskset -a -cp 0-$((K-1)) $P > /dev/null
$C osd pool rm bench bench --yes-i-really-really-mean-it >/dev/null 2>&1
$C osd pool create bench 64 64 --autoscale-mode=off >/dev/null 2>&1; $C osd pool set bench size 1 --yes-i-really-mean-it >/dev/null 2>&1
until $C pg stat 2>/dev/null | grep -qE '^[0-9]+ pgs: [0-9]+ active\+clean;'; do sleep 2; done
taskset -a -cp 0-7 $P > /dev/null   # prefill fast
for c in $(seq 1 16); do taskset -c 8-15 bin/rados -p bench bench 5 write -t 16 -b 4096 --no-cleanup --run-name c$c >/dev/null 2>&1 & done; wait
taskset -a -cp 0-$((K-1)) $P > /dev/null
for c in $(seq 1 16); do taskset -c 8-15 bin/rados -p bench bench 25 rand -t 16 --run-name c$c > $o/c$c.out 2>&1 & done
sleep 5
op0=$($C daemon osd.0 perf dump osd 2>/dev/null | python3 -c 'import json,sys; print(json.load(sys.stdin)["osd"]["op"])')
if [ -n "$DW" ]; then REC="-F 199 --call-graph dwarf,32768"; T=6; else REC="-F 999 -g"; T=12; fi
perf stat -x, -e cycles -p $P -o $o/osd.stat -- perf record $REC -p $P -o $o/osd.data -- sleep $T > /dev/null 2>&1
op1=$($C daemon osd.0 perf dump osd 2>/dev/null | python3 -c 'import json,sys; print(json.load(sys.stdin)["osd"]["op"])')
wait
echo $((op1 - op0)) > $o/ops
echo "$L K=$K ops_in_window=$((op1 - op0)) IOPS=$(cat $o/c*.out | awk '/^Average IOPS/{s+=$3} END{print s}')"
