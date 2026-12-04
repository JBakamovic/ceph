#!/bin/bash
B=/home/dev/ceph/build-rel; cd $B; export CEPH_CONF=/home/dev/osd-scale/ceph.conf
rgwpids() { for p in $(pgrep -f -- "-c $CEPH_CONF -n client.admin --rgw_frontends"); do case "$(cat /proc/$p/comm 2>/dev/null)" in radosgw*) echo $p;; esac; done; }
for v in nodelay lazy; do
  for p in $(rgwpids); do kill $p; done; while [ -n "$(rgwpids)" ]; do sleep 1; done
  systemd-run --user --scope --quiet --unit=osd-scale-rgw-$(date +%H%M%S%N) taskset -c 8-11 /home/dev/hunt/radosgw.$v -c $CEPH_CONF -n client.admin --rgw_frontends="beast port=8300 tcp_nodelay=1 request_timeout_ms=2000" --log-file=/home/dev/osd-scale/out/rgw.log > /dev/null 2>&1 < /dev/null
  for i in $(seq 1 60); do curl -s -m 2 -o /dev/null http://localhost:8300/ && break; sleep 2; done
  echo "### radosgw.$v (request_timeout_ms=2000), running: $(rgwpids | wc -w)"
  python3 -I /home/dev/hunt/timeout-check.py
done
echo TIMEOUT DONE
