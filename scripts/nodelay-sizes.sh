#!/bin/bash
B=/home/dev/ceph/build-rel; cd $B; export CEPH_CONF=/home/dev/osd-scale/ceph.conf
for nd in 0 1; do
  P=$(pgrep -x radosgw); [ -n "$P" ] && { kill $P; while kill -0 $P 2>/dev/null; do sleep 1; done; }
  FE="beast port=8300"; [ $nd = 1 ] && FE="beast port=8300 tcp_nodelay=1"
  systemd-run --user --scope --quiet --unit=osd-scale-rgw-$(date +%H%M%S)-$nd taskset -c 8-11 bin/radosgw -c $CEPH_CONF -n client.admin --rgw_frontends="$FE" --log-file=/home/dev/osd-scale/out/rgw.log > /dev/null 2>&1 < /dev/null
  for i in $(seq 1 60); do curl -s -m 2 -o /dev/null http://localhost:8300/ && break; sleep 2; done
  echo "### tcp_nodelay=$nd"
  for obj in o7 o64k o1m; do
    echo "  GET $obj, 1 conn: $(taskset -c 12-15 wrk -t1 -c1 -d5s http://localhost:8300/pub/$obj 2>&1 | awk '/Latency/{l=$2} /Requests\/sec/{r=$2} END{print "latency " l ", " r " req/s"}')"
  done
  for c in 16 64; do
    echo "  GET o7, $c conns: $(taskset -c 12-15 wrk -t4 -c$c -d8s http://localhost:8300/pub/o7 2>&1 | awk '/Latency/{l=$2} /Requests\/sec/{r=$2} END{print "latency " l ", " r " req/s"}')"
  done
  taskset -c 12-15 /home/dev/s3venv/bin/python -I - "$nd" <<'PY'
import os, statistics, sys, time, boto3
from botocore.config import Config
s3 = boto3.client("s3", endpoint_url="http://localhost:8300", aws_access_key_id="PERFKEY0000000000000",
                  aws_secret_access_key="PERFSECRET00000000000000000000000000000000", region_name="default",
                  config=Config(max_pool_connections=1))
body = os.urandom(4096); lat = []
for i in range(200):  # fresh keys per setting: no overwrite path
    t = time.perf_counter(); s3.put_object(Bucket="pub", Key=f"put-nd{sys.argv[1]}-{i}", Body=body); lat.append((time.perf_counter() - t) * 1000)
lat = lat[10:]
print(f"  boto3 PUT 4KiB new keys: median {statistics.median(lat):6.2f} ms  p90 {sorted(lat)[int(len(lat)*.9)]:6.2f} ms")
PY
done
echo SIZES DONE
