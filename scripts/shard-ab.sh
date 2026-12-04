#!/bin/bash
# main vs sharded perf counters: random reads at 1 and 8 OSD cores, writes at 8 cores.
B=/home/dev/ceph/build-rel; cd $B; export CEPH_CONF=/home/dev/osd-scale/ceph.conf; C="timeout 120 bin/ceph"
osdpid() { for p in $(pgrep -f -- '-i 0 -c /home/dev/osd-scale/ceph.conf'); do case "$(cat /proc/$p/comm 2>/dev/null)" in ceph-osd*) echo $p;; esac; done; }
printf "%-6s %-6s %-5s %5s %9s %12s %10s\n" round var mode cores IOPS cyc/op osd_cores
for r in 1 2; do for v in main shard; do
  BIN=/home/dev/hunt/ceph-osd.$v
  old=$(osdpid); [ -n "$old" ] && kill $old; while [ -n "$(osdpid)" ]; do sleep 1; done
  taskset -c 0-7 $BIN -i 0 -c $CEPH_CONF 2>/dev/null; sleep 5
  until $C pg stat 2>/dev/null | grep -qE '^[0-9]+ pgs: [0-9]+ active\+clean;'; do sleep 2; done
  P=$(osdpid); [ "$(readlink /proc/$P/exe)" = "$BIN" ] || { echo "ERROR $v: osd runs $(readlink /proc/$P/exe)"; exit 1; }
  for pt in rand:1 rand:8 write:8; do
    mode=${pt%%:*}; K=${pt#*:}
    taskset -a -cp 0-$((K-1)) $P > /dev/null
    $C osd pool rm bench bench --yes-i-really-really-mean-it >/dev/null 2>&1
    L=sh-$v-$mode-$K-$r
    /home/dev/hunt/osd-sweep.sh $L $mode 16 > /dev/null
    d=/home/dev/osd-scale/sweep-$L; iops=$(cat $d/c16-*.out | awk '/^Average IOPS/{s+=$3} END{print s}')
    awk -F, -v r=$r -v v=$v -v m=$mode -v K=$K -v io=$iops '$3=="cycles"{c=$1} $3=="task-clock"{t=$1}
      END{printf "%-6s %-6s %-5s %5d %9d %12.0f %10.2f\n", r, v, m, K, io, c/(io*14), t/1000/14}' $d/osd-16.stat
  done
  taskset -a -cp 0-7 $P > /dev/null
done; done
echo SHARD AB DONE
