#!/bin/bash
B=/home/dev/ceph/build-rel; cd $B; export CEPH_CONF=/home/dev/osd-scale/ceph.conf; C="timeout 120 bin/ceph"
osdpid() { for p in $(pgrep -f -- '-i 0 -c /home/dev/osd-scale/ceph.conf'); do case "$(cat /proc/$p/comm 2>/dev/null)" in ceph-osd*) echo $p;; esac; done; }
for v in main shard; do
  BIN=/home/dev/hunt/ceph-osd.$v
  old=$(osdpid); [ -n "$old" ] && kill $old; while [ -n "$(osdpid)" ]; do sleep 1; done
  taskset -c 0-7 $BIN -i 0 -c $CEPH_CONF 2>/dev/null; sleep 5
  until $C pg stat 2>/dev/null | grep -qE '^[0-9]+ pgs: [0-9]+ active\+clean;'; do sleep 2; done
  P=$(osdpid)
  $C osd pool rm bench bench --yes-i-really-really-mean-it >/dev/null 2>&1
  $C osd pool create bench 64 64 --autoscale-mode=off >/dev/null 2>&1; $C osd pool set bench size 1 --yes-i-really-mean-it >/dev/null 2>&1
  until $C pg stat 2>/dev/null | grep -qE '^[0-9]+ pgs: [0-9]+ active\+clean;'; do sleep 2; done
  for c in $(seq 1 16); do taskset -c 8-15 bin/rados -p bench bench 5 write -t 16 -b 4096 --no-cleanup --run-name c$c >/dev/null 2>&1 & done; wait
  for c in $(seq 1 16); do taskset -c 8-15 bin/rados -p bench bench 20 rand -t 16 --run-name c$c >/dev/null 2>&1 & done
  sleep 4; perf record -q -F 999 -g -p $P -o /tmp/shprof-$v.data -- sleep 10 >/dev/null 2>&1; wait
  echo "## $v"
  perf report -i /tmp/shprof-$v.data --no-children --sort sym -g none --stdio 2>/dev/null | grep -E '__aarch64_ldadd8_acq_rel|__aarch64_ldadd8_relax|PerfCounters::(inc|tinc|tinc_with_max)$|PerfCounters::(inc|tinc)\b' | head -6
done
echo SHPROF DONE
