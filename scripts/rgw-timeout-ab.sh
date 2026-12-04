#!/bin/bash
# A/B: how often does radosgw crash instead of exiting 1 when rgw_init_timeout fires?
# Usage: rgw-timeout-ab.sh <label> <runs>   (uses ~/ceph/build/bin/radosgw as currently built)
set -u
label=$1
runs=$2
out=/home/dev/repro-rgw/ab-$label
rm -rf "$out"; mkdir -p "$out"
cd /home/dev/ceph/build || exit 1
export CEPH_CONF=/home/dev/repro-rgw/ceph.conf
for i in $(seq 1 "$runs"); do
  timeout 8 bin/radosgw -f -c "$CEPH_CONF" -n client.admin --rgw_init_timeout=1 \
    --rgw_frontends="beast port=8300" --log-file="$out/rgw.$i.log" > "$out/rgw.$i.out" 2>&1
  echo "$i $?" >> "$out/codes.txt"
done
fired=$(awk '$2!=124' "$out/codes.txt" | wc -l)
clean=$(awk '$2==1' "$out/codes.txt" | wc -l)
crash=$(awk '$2!=124 && $2!=1' "$out/codes.txt" | wc -l)
echo "$label: runs=$runs timeout_fired=$fired clean_exit1=$clean crashed=$crash codes: $(awk '{print $2}' "$out/codes.txt" | sort | uniq -c | tr '\n' ' ')"
