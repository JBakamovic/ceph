#!/bin/bash
B=/home/dev/ceph/build-rel; cd $B; export CEPH_CONF=/home/dev/osd-scale/ceph.conf
for nd in 0 1; do
  P=$(pgrep -x radosgw); [ -n "$P" ] && { kill $P; while kill -0 $P 2>/dev/null; do sleep 1; done; }
  FE="beast port=8300"; [ $nd = 1 ] && FE="beast port=8300 tcp_nodelay=1"
  systemd-run --user --scope --quiet --unit=osd-scale-rgw-$(date +%H%M%S)-$nd taskset -c 8-11 bin/radosgw -c $CEPH_CONF -n client.admin --rgw_frontends="$FE" --log-file=/home/dev/osd-scale/out/rgw.log > /dev/null 2>&1 < /dev/null
  for i in $(seq 1 60); do curl -s -m 2 -o /dev/null http://localhost:8300/ && break; sleep 2; done
  echo "### tcp_nodelay=$nd (median GET latency, 1 keep-alive connection)"
  for mss in 1448 8948; do taskset -c 12-15 python3 -I /home/dev/hunt/msslat.py $mss 256 1024 2048 4096 8192 16384 32768; done
done
echo MSS DONE
