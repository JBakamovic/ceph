#!/bin/bash
# Reproduce post-split pg-log walk. Usage: split-ab.sh <label> <osd-binary>
L=$1; BIN=$2
cd /home/dev/ceph/build-rel || exit 1
export CEPH_CONF=/home/dev/rgw-perf/ceph.conf
C="timeout 120 bin/ceph"
osdpid() { for p in $(pgrep -f -- '-i 0 -c /home/dev/rgw-perf/ceph.conf'); do case "$(cat /proc/$p/comm 2>/dev/null)" in ceph-osd*) echo $p;; esac; done; }
clean() { until $C pg stat 2>/dev/null | grep -qE '^[0-9]+ pgs: [0-9]+ active\+clean;'; do sleep 3; done; }
old=$(osdpid); [ -n "$old" ] && kill $old; while [ -n "$(osdpid)" ]; do sleep 1; done
taskset -c 0-7 $BIN -i 0 -c $CEPH_CONF 2>/dev/null; sleep 5; clean
P=$(osdpid); [ "$(readlink /proc/$P/exe)" = "$BIN" ] || { echo "$L: ERROR wrong binary"; exit 1; }
$C osd pool rm split split --yes-i-really-really-mean-it >/dev/null 2>&1
# wait until the OSD has really removed the old pool's PGs (deletion runs in background)
base=$($C pool ls 2>/dev/null >/dev/null; $C osd pool ls detail 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="pg_num") s+=$(i+1)} END{print s}')
until [ "$($C daemon osd.0 status 2>/dev/null | awk -F: '/num_pgs/{gsub(/[ ,]/,"",$2); print $2}')" = "$base" ]; do sleep 5; done
echo "$L: osd holds $base pgs before test"
$C osd pool create split 4 4 --autoscale-mode=off >/dev/null 2>&1; $C osd pool application enable split rados >/dev/null 2>&1; clean
# fill: ~3x the per-PG target, so the 4 parent logs are full and trimmed
taskset -c 8-15 bin/rados -p split bench 60 write -t 16 -b 4096 --no-cleanup >/dev/null 2>&1
pid=$($C osd pool ls detail 2>/dev/null | awk '$3=="'"'"'split'"'"'"{print $2}')
logs() { $C pg dump pgs 2>/dev/null | awk -v p="$pid." 'NR==1{for(i=1;i<=NF;i++){if($i=="LOG")c=i; if($i=="VERSION")v=i}} index($1,p)==1 {print $1"="$c"("$v")"}' | sort -t= -k2 -n -r | head -3 | tr '\n' ' '; }
echo "$L: pool $pid before split, top pg log sizes: $(logs)"
$C osd pool set split pg_num 64 >/dev/null 2>&1; $C osd pool set split pgp_num 64 >/dev/null 2>&1
until [ "$($C pg ls-by-pool split 2>/dev/null | grep -c '^[0-9]*\.')" -ge 64 ]; do sleep 3; done; clean
echo "$L: after split, top pg log sizes (version span): $(logs)"
cpu() { awk '{print $14+$15}' /proc/$P/stat; }
perf record -q -F 999 -g -p $P -o /tmp/split-$L.data -- sleep 30 >/dev/null 2>&1 &
PR=$!
c0=$(cpu); out=$(taskset -c 8-15 bin/rados -p split bench 30 write -t 16 -b 4096 --no-cleanup 2>/dev/null); c1=$(cpu)
wait $PR
share=$(perf report -i /tmp/split-$L.data --no-children --sort sym --stdio 2>/dev/null | awk '/calc_trim_to_aggressive/{print $1; f=1} END{if(!f) print "0%"}' | head -1)
n=$(echo "$out" | awk '/Total writes made/{print $4}')
echo "$L: post-split 30s: writes=$n IOPS=$(echo "$out" | awk '/Average IOPS/{print $3}') osd_cpu_per_write=$(awk -v d=$((c1-c0)) -v n=$n 'BEGIN{printf "%.3f ms", d*10/n}') calc_trim_to_aggressive=$share of osd cpu"
