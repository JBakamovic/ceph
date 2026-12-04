#!/bin/bash
# Upper bound for perf counter cost: main OSD, perf=true vs perf=false, at 1 and 8 cores, random reads.
B=/home/dev/ceph/build-rel; cd $B; export CEPH_CONF=/home/dev/osd-scale/ceph.conf; C="timeout 120 bin/ceph"
osdpid() { for p in $(pgrep -f -- '-i 0 -c /home/dev/osd-scale/ceph.conf'); do case "$(cat /proc/$p/comm 2>/dev/null)" in ceph-osd*) echo $p;; esac; done; }
BIN=/home/dev/hunt/ceph-osd.shard
old=$(osdpid); [ -n "$old" ] && kill $old; while [ -n "$(osdpid)" ]; do sleep 1; done
taskset -c 0-7 $BIN -i 0 -c $CEPH_CONF 2>/dev/null; sleep 5
until $C pg stat 2>/dev/null | grep -qE '^[0-9]+ pgs: [0-9]+ active\+clean;'; do sleep 2; done
P=$(osdpid)
printf "%-6s %-5s %5s %9s %12s %10s\n" round tracker cores IOPS osd_cyc/op osd_cores
for r in 1 2; do for pf in true false; do for K in 1 8; do
  $C config set osd osd_enable_op_tracker $pf >/dev/null 2>&1; sleep 2
  [ "$($C daemon osd.0 config get osd_enable_op_tracker 2>/dev/null | grep -o 'true\|false')" = "$pf" ] || { echo "ERROR tracker not $pf"; exit 1; }
  taskset -a -cp 0-$((K-1)) $P > /dev/null
  $C osd pool rm bench bench --yes-i-really-really-mean-it >/dev/null 2>&1
  /home/dev/hunt/osd-sweep.sh ot-$pf-$K-$r rand 16 | tail -1 | awk -v r=$r -v pf=$pf -v K=$K '{printf "%-6s %-5s %5d %9d %12d %10.2f\n", r, pf, K, $4, $6, $5}'
done; done; done
$C config set osd osd_enable_op_tracker true >/dev/null 2>&1
taskset -a -cp 0-7 $P > /dev/null
echo OPTRACK DONE
