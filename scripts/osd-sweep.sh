#!/bin/bash
# OSD scaling sweep. Usage: osd-sweep.sh <label> <write|rand> <clients...>
L=$1; MODE=$2; shift 2
B=/home/dev/ceph/build-rel; cd $B; export CEPH_CONF=/home/dev/osd-scale/ceph.conf
C="timeout 120 bin/ceph"; out=/home/dev/osd-scale/sweep-$L; mkdir -p $out
$C osd pool create bench 64 64 --autoscale-mode=off >/dev/null 2>&1; $C osd pool set bench size 1 --yes-i-really-mean-it >/dev/null 2>&1
$C osd pool application enable bench rados >/dev/null 2>&1
until $C pg stat 2>/dev/null | grep -qE '^[0-9]+ pgs: [0-9]+ active\+clean;'; do sleep 2; done
P=$(for p in $(pgrep -f -- '-c /home/dev/osd-scale/ceph.conf'); do case "$(cat /proc/$p/comm 2>/dev/null)" in ceph-osd*) echo $p;; esac; done)
if [ "$MODE" = rand ]; then  # prefill objects for reads, one run-name per client slot
  for c in $(seq 1 16); do taskset -c 8-15 bin/rados -p bench bench 5 write -t 16 -b 4096 --no-cleanup --run-name c$c >/dev/null 2>&1 & done; wait
fi
printf "%-8s %-5s %7s %9s %9s %12s %10s %9s\n" label mode clients IOPS osd_cores osd_cyc/op osd_csw/op lat_ms
for N in "$@"; do
  for c in $(seq 1 $N); do
    if [ "$MODE" = rand ]; then taskset -c 8-15 bin/rados -p bench bench 20 rand -t 16 --run-name c$c > $out/c$N-$c.out 2>&1 &
    else taskset -c 8-15 bin/rados -p bench bench 20 write -t 16 -b 4096 --no-cleanup --run-name c$N-$c > $out/c$N-$c.out 2>&1 & fi
  done
  sleep 3
  # OSD-side ops completed in the window, from the OSD's own perf counters
  op0=$($C daemon osd.0 perf dump osd 2>/dev/null | python3 -c 'import json,sys; d=json.load(sys.stdin)["osd"]; print(d["op"])')
  perf stat -x, -e task-clock,cycles,context-switches -p $P -o $out/osd-$N.stat -- sleep 14 > /dev/null 2>&1
  op1=$($C daemon osd.0 perf dump osd 2>/dev/null | python3 -c 'import json,sys; d=json.load(sys.stdin)["osd"]; print(d["op"])')
  wait
  iops=$(cat $out/c$N-*.out | awk '/^Average IOPS/{s+=$3} END{print s}')
  lat=$(cat $out/c$N-*.out | awk '/^Average Latency/{s+=$3; n++} END{printf "%.2f", 1000*s/n}')
  ops=$(cat $out/c$N-*.out | awk '/^Total (writes|reads) made/{s+=$4} END{print s}')
  wops=$((op1 - op0))
  awk -F, -v L=$L -v M=$MODE -v N=$N -v io=$iops -v ops=$wops -v lat=$lat '$3=="task-clock"{t=$1} $3=="cycles"{c=$1} $3=="context-switches"{s=$1}
    END{printf "%-8s %-5s %7d %9d %9.2f %12.0f %10.2f %9s\n", L, M, N, io, t/1000/14, c/ops, s/ops, lat}' $out/osd-$N.stat
done
