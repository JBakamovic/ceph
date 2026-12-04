#!/bin/bash
# Usage: osd-ab.sh <label> <osd-binary> <runs>
L=$1; BIN=$2; R=$3
cd /home/dev/ceph/build-rel || exit 1
export CEPH_CONF=/home/dev/rgw-perf/ceph.conf
osdpid() { for p in $(pgrep -f -- '-i 0 -c /home/dev/rgw-perf/ceph.conf'); do
  case "$(cat /proc/$p/comm 2>/dev/null)" in ceph-osd*) echo $p;; esac; done; }
old=$(osdpid); [ -n "$old" ] && kill $old; while [ -n "$(osdpid)" ]; do sleep 1; done
taskset -c 0-7 $BIN -i 0 -c $CEPH_CONF; sleep 5
until timeout 30 bin/ceph pg stat 2>/dev/null | grep -qE '^[0-9]+ pgs: [0-9]+ active\+clean;'; do sleep 3; done
P=$(osdpid)
[ "$(echo "$P" | wc -w)" = 1 ] || { echo "$L: ERROR expected 1 osd pid, got '$P'"; exit 1; }
[ "$(readlink /proc/$P/exe)" = "$BIN" ] || { echo "$L: ERROR osd runs $(readlink /proc/$P/exe), not $BIN"; exit 1; }
echo "$L: osd pid $P runs $BIN"
cpu() { awk '{print $14+$15}' /proc/$P/stat; }
for i in $(seq 1 $R); do
  c0=$(cpu); out=$(taskset -c 8-15 /home/dev/s3venv/bin/python -I /home/dev/hunt/s3mp.py http://localhost:8200 16 200 4096 put); c1=$(cpu)
  ops=$(echo "$out" | grep -oE 'ops=[0-9]+ ' | tr -dc 0-9); rate=$(echo "$out" | grep -oE 'ops/s=[0-9]+' | tr -dc 0-9)
  echo "$L run $i: PUT/s=$rate  osd_cpu_per_PUT=$(awk -v d=$((c1-c0)) -v n=$ops 'BEGIN{printf "%.2f ms", d*10/n}')  errors=$(echo "$out" | grep -oE 'errors=[0-9]+' | tr -dc 0-9)"
done
