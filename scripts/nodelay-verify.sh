#!/bin/bash
B=/home/dev/ceph/build-rel; cd $B; export CEPH_CONF=/home/dev/osd-scale/ceph.conf
for fe in "beast port=8300" "beast port=8300 tcp_nodelay=0" "beast port=8300 tcp_nodelay=1"; do
  for P in $(pgrep -f -- "-c $CEPH_CONF -n client.admin --rgw_frontends"); do case "$(cat /proc/$P/comm 2>/dev/null)" in radosgw*) kill $P; while kill -0 $P 2>/dev/null; do sleep 1; done;; esac; done
  systemd-run --user --scope --quiet --unit=osd-scale-rgw-$(date +%H%M%S%N) taskset -c 8-11 /home/dev/hunt/radosgw.nodelay -c $CEPH_CONF -n client.admin --rgw_frontends="$fe" --log-file=/home/dev/osd-scale/out/rgw.log > /dev/null 2>&1 < /dev/null
  for i in $(seq 1 60); do curl -s -m 2 -o /dev/null http://localhost:8300/ && break; sleep 2; done
  echo "running: $(for p in $(pgrep -f -- "-c $CEPH_CONF -n client.admin --rgw_frontends"); do case "$(cat /proc/$p/comm)" in radosgw*) tr "\0" " " < /proc/$p/cmdline | grep -o "rgw_frontends=.*" | cut -d" " -f1-4;; esac; done)"
  echo "### patched radosgw, rgw_frontends=\"$fe\", MSS 1448"
  taskset -c 12-15 python3 -I /home/dev/hunt/msslat2.py 1448 /pub/s256 /pub/s1024 /pub/no-such-key
done
echo VERIFY DONE
