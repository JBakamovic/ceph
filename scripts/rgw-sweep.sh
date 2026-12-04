#!/bin/bash
# RGW core scaling. Usage: rgw-sweep.sh <label> <rgw-binary> <conns> <cores...>   (extra radosgw args in RGW_ARGS)
L=$1; BIN=$2; CONNS=$3; shift 3
B=/home/dev/ceph/build-rel; cd $B; export CEPH_CONF=/home/dev/osd-scale/ceph.conf
rgwpids() { for p in $(pgrep -f -- "-c $CEPH_CONF -n client.admin --rgw_frontends"); do case "$(cat /proc/$p/comm 2>/dev/null)" in radosgw*) echo $p;; esac; done; }
out=/home/dev/osd-scale/rgw-$L; mkdir -p $out
printf "%-10s %5s %9s %10s %10s %12s %9s\n" label cores req/s req/s/core rgw_cores cyc/req lat_avg
for K in "$@"; do
  for p in $(rgwpids); do kill $p; done; while [ -n "$(rgwpids)" ]; do sleep 1; done
  systemd-run --user --scope --quiet --unit=osd-scale-rgw-$(date +%H%M%S%N) taskset -c 8-$((8+K-1)) $BIN -c $CEPH_CONF -n client.admin --rgw_frontends="beast port=8300${FE_EXTRA:+ $FE_EXTRA}" --log-file=/home/dev/osd-scale/out/rgw.log ${RGW_ARGS:-} > /dev/null 2>&1 < /dev/null
  for i in $(seq 1 60); do curl -s -m 2 -o /dev/null http://localhost:8300/ && break; sleep 2; done
  P=$(rgwpids); [ "$(echo $P | wc -w)" = 1 ] || { echo "ERROR: rgw pids '$P'"; exit 1; }
  taskset -c 12-15 wrk -t4 -c$CONNS -d5s -s /home/dev/hunt/rand-get.lua http://localhost:8300 > /dev/null 2>&1   # warm-up
  taskset -c 12-15 wrk -t4 -c$CONNS -d20s -s /home/dev/hunt/rand-get.lua http://localhost:8300 > $out/wrk-$K.out 2>&1 &
  W=$!; sleep 3
  perf stat -x, -e task-clock,cycles -p $P -o $out/rgw-$K.stat -- sleep 14 > /dev/null 2>&1
  wait $W
  rps=$(awk '/Requests\/sec/{print $2}' $out/wrk-$K.out); lat=$(awk '/Latency/{print $2}' $out/wrk-$K.out)
  awk -F, -v L=$L -v K=$K -v r=$rps -v lat=$lat '$3=="task-clock"{t=$1} $3=="cycles"{c=$1}
    END{printf "%-10s %5d %9.0f %10.0f %10.2f %12.0f %9s\n", L, K, r, r/K, t/1000/14, c/(r*14), lat}' $out/rgw-$K.stat
done
