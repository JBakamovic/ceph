#!/bin/bash
# Make radosgw's frontend fail to start, N times, and record whether radosgw
# exits promptly (expected) or hangs in shutdown. The frontend is pointed at
# 192.0.2.1 (TEST-NET-1, not configured on this host), so bind() fails with
# EADDRNOTAVAIL and radosgw takes the same "frontend init failed -> shutdown"
# path as with a port that is already in use. No listener is opened.
# Usage: rgw-portbusy.sh <label> <runs>
set -u
label=$1; runs=$2
out=/home/dev/repro-rgw/frontendfail-$label
rm -rf "$out"; mkdir -p "$out"
cd /home/dev/ceph/build || exit 1
export CEPH_CONF=/home/dev/repro-rgw/ceph.conf
for i in $(seq 1 "$runs"); do
  s=$(date +%s)
  timeout -k 5 90 bin/radosgw -f -c "$CEPH_CONF" -n client.admin \
    --rgw_frontends="beast endpoint=192.0.2.1:8300" \
    --log-file="$out/rgw.$i.log" > "$out/rgw.$i.out" 2>&1
  rc=$?
  echo "$i rc=$rc secs=$(( $(date +%s) - s ))" >> "$out/results.txt"
done
hung=$(grep -cE 'rc=(124|137)' "$out/results.txt")
echo "$label: runs=$runs hung(>90s)=$hung exited=$((runs - hung)) | exit codes: $(sed -E 's/.*rc=([0-9]+).*/\1/' "$out/results.txt" | sort | uniq -c | tr '\n' ' ')| exit times(s) of non-hung: $(grep -vE 'rc=(124|137)' "$out/results.txt" | sed -E 's/.*secs=//' | sort -n | tr '\n' ' ')"
