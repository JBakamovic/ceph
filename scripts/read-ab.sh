#!/bin/bash
# A/B OSD variants on 8 cores, 16 random-read clients. Usage: read-ab.sh <rounds> <variant...>
R=$1; shift
B=/home/dev/ceph/build-rel; cd $B; export CEPH_CONF=/home/dev/osd-scale/ceph.conf; C="timeout 120 bin/ceph"
osdpid() { for p in $(pgrep -f -- '-i 0 -c /home/dev/osd-scale/ceph.conf'); do case "$(cat /proc/$p/comm 2>/dev/null)" in ceph-osd*) echo $p;; esac; done; }
printf "%-6s %-6s %9s %12s %10s %14s %14s\n" round var IOPS osd_cyc/op osd_cores maybe_share_map history_queue
for r in $(seq 1 $R); do for v in "$@"; do
  BIN=/home/dev/hunt/ceph-osd.$v
  old=$(osdpid); [ -n "$old" ] && kill $old; while [ -n "$(osdpid)" ]; do sleep 1; done
  taskset -c 0-7 $BIN -i 0 -c $CEPH_CONF 2>/dev/null; sleep 5
  until $C pg stat 2>/dev/null | grep -qE '^[0-9]+ pgs: [0-9]+ active\+clean;'; do sleep 2; done
  P=$(osdpid); [ "$(readlink /proc/$P/exe)" = "$BIN" ] || { echo "ERROR $v: osd runs $(readlink /proc/$P/exe)"; exit 1; }
  $C osd pool rm bench bench --yes-i-really-really-mean-it >/dev/null 2>&1
  line=$(/home/dev/hunt/osd-sweep.sh ab-$v-$r rand 16 | tail -1)
  # mechanism check: short profile, share of the two spin-lock sites
  for c in $(seq 1 16); do taskset -c 8-15 bin/rados -p bench bench 12 rand -t 16 --run-name c$c > /dev/null 2>&1 & done
  sleep 3; perf record -q -F 999 -g -p $P -o /tmp/ab-$v.data -- sleep 6 > /dev/null 2>&1; wait
  shares=$(perf report -i /tmp/ab-$v.data --children --sort sym -g none --stdio 2>/dev/null | awk '/OSDService::maybe_share_map/ && !m {m=$1} /OpTracker::record_history_op/ && !h {h=$1} END{printf "%s %s", (m?m:"0%"), (h?h:"0%")}')
  echo "$line" | awk -v r=$r -v v=$v -v s="$shares" '{split(s,a," "); printf "%-6s %-6s %9d %12d %10.2f %14s %14s\n", r, v, $4, $6, $5, a[1], a[2]}'
done; done
echo READ AB DONE
