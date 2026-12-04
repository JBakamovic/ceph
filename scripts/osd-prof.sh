#!/bin/bash
# Profile the memstore OSD under N write clients. Usage: osd-prof.sh <label> <clients>
L=$1; N=$2; B=/home/dev/ceph/build-rel; cd $B; export CEPH_CONF=/home/dev/osd-scale/ceph.conf
C="timeout 120 bin/ceph"; o=/home/dev/osd-scale/prof-$L; mkdir -p $o
$C osd pool create bench 64 64 --autoscale-mode=off >/dev/null 2>&1; $C osd pool set bench size 1 --yes-i-really-mean-it >/dev/null 2>&1
until $C pg stat 2>/dev/null | grep -qE '^[0-9]+ pgs: [0-9]+ active\+clean;'; do sleep 2; done
P=$(for p in $(pgrep -f -- '-c /home/dev/osd-scale/ceph.conf'); do case "$(cat /proc/$p/comm 2>/dev/null)" in ceph-osd*) echo $p;; esac; done)
for c in $(seq 1 $N); do taskset -c 8-15 bin/rados -p bench bench 20 write -t 16 -b 4096 --no-cleanup --run-name p$L-$c > $o/c$c.out 2>&1 & done
sleep 3
( mpstat -P 0-7 12 1 > $o/mpstat.out 2>&1 & ) ; perf record -F 999 -g -p $P -o $o/osd.data -- sleep 12 > /dev/null 2>&1
wait
$C osd pool rm bench bench --yes-i-really-really-mean-it >/dev/null 2>&1
echo "$L IOPS=$(cat $o/c*.out | awk '/^Average IOPS/{s+=$3} END{print s}')"
