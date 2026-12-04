#!/bin/bash
# OSD core-scaling: pin all OSD threads to K cores, 16 clients. Usage: core-sweep.sh <label> <cores...>
L=$1; shift
B=/home/dev/ceph/build-rel; cd $B; export CEPH_CONF=/home/dev/osd-scale/ceph.conf
C="timeout 120 bin/ceph"
for p in $(pgrep -f -- '-c /home/dev/osd-scale/ceph.conf'); do case "$(cat /proc/$p/comm)" in ceph-mon|ceph-mgr) taskset -a -cp 15 $p >/dev/null;; esac; done
P=$(for p in $(pgrep -f -- '-c /home/dev/osd-scale/ceph.conf'); do case "$(cat /proc/$p/comm 2>/dev/null)" in ceph-osd*) echo $p;; esac; done)
for K in "$@"; do
  taskset -a -cp 0-$((K-1)) $P > /dev/null
  for mode in write rand; do
    $C osd pool rm bench bench --yes-i-really-really-mean-it >/dev/null 2>&1
    r=$(/home/dev/hunt/osd-sweep.sh $L-c$K $mode 16 | tail -1)
    echo "cores=$K $r" | awk -v K=$K '{printf "%s  iops/core=%.0f\n", $0, $5/K}'
  done
done
