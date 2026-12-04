#!/bin/bash
# Bug hunt: run varied workloads against a sanitizer-built vstart cluster.
# Usage: hunt.sh <build-dir> <report-dir>     (e.g. build-asan ~/asan-daemon)
# Runs on its own ports so it does not touch the cluster in ~/ceph/build.
set -u
B=$1
R=$2
LOG=$R/hunt.log
mkdir -p "$R"
exec >> "$LOG" 2>&1
cd "$B" || exit 1
export CEPH_CONF=$B/ceph.conf
C="timeout 300 $B/bin/ceph"
step() { echo "== $(date '+%F %T') $*"; }
alive() {
  local n; n=$(pgrep -fc -- "-c $B/ceph.conf")
  step "daemons alive: $n/7, sanitizer report files: $(ls $R | grep -cE '^(asan|tsan)\.')"
}
wait_clean() {   # wait up to $1 seconds for all PGs active+clean
  local end=$(( $(date +%s) + ${1:-900} ))
  while [ "$(date +%s)" -lt "$end" ]; do
    $C pg stat 2>/dev/null | grep -qE '^[0-9]+ pgs: [0-9]+ active\+clean;' && { step "pgs clean"; return 0; }
    sleep 10
  done
  step "WARN pgs not clean after ${1:-900}s: $($C pg stat 2>&1 | head -1)"
}
osd_pid() { pgrep -f -- "ceph-osd -i $1 -c $B/ceph.conf"; }

step "start cluster ($B)"
CEPH_PORT=40100 MON=1 MGR=1 OSD=4 MDS=0 RGW=1 timeout 900 ../src/vstart.sh -n --without-dashboard --rgw_port 8100 > "$R/vstart.out" 2>&1
step "vstart exit=$?"
sleep 20; alive; wait_clean 600

step "phase 1: rados bench, replicated pool"
$C osd pool create rbench 32 && $C osd pool application enable rbench rados
timeout 900 bin/rados bench -p rbench 60 write -t 16 --no-cleanup | tail -3
timeout 600 bin/rados bench -p rbench 30 seq -t 16 | tail -2
timeout 600 bin/rados bench -p rbench 30 rand -t 16 | tail -2
alive

step "phase 2: erasure-coded pool"
$C osd erasure-code-profile set ec21 k=2 m=1 crush-failure-domain=osd
$C osd pool create ecpool 32 32 erasure ec21 && $C osd pool set ecpool allow_ec_overwrites true && $C osd pool application enable ecpool rados
timeout 900 bin/rados bench -p ecpool 60 write -t 16 --no-cleanup | tail -3
timeout 600 bin/rados bench -p ecpool 30 rand -t 16 | tail -2
alive

/home/dev/hunt/rbd-phase.sh "$B" "$R"
exec >> "$LOG" 2>&1

step "phase 4: omap, xattrs, pool snapshots"
$C osd pool create misc 16 && $C osd pool application enable misc rados
for i in $(seq 1 200); do
  bin/rados -p misc put o$i /etc/hostname
  bin/rados -p misc setomapval o$((i % 20)) k$i v$i
  bin/rados -p misc setxattr o$i attr$((i % 5)) val$i
done
bin/rados -p misc mksnap ps1
for i in $(seq 1 50); do bin/rados -p misc put o$i /etc/os-release; done
bin/rados -p misc rollback o7 ps1
bin/rados -p misc listomapvals o3 | tail -1
bin/rados -p misc rmsnap ps1
alive

step "phase 5: thrash OSDs under I/O"
timeout 1200 bin/rados bench -p rbench 240 write -t 16 --no-cleanup > "$R/thrash-bench-rep.out" 2>&1 &
timeout 1200 bin/rados bench -p ecpool 240 write -t 8 --no-cleanup > "$R/thrash-bench-ec.out" 2>&1 &
sleep 30
for osd in 1 3; do
  step "kill -9 osd.$osd (pid $(osd_pid $osd))"
  kill -9 "$(osd_pid $osd)"
  sleep 40
  step "restart osd.$osd"
  bin/ceph-osd -i $osd -c "$B/ceph.conf"
  sleep 40
done
step "osd out/in (backfill)"
$C osd out 2; sleep 60; $C osd in 2
wait
tail -2 "$R/thrash-bench-rep.out" "$R/thrash-bench-ec.out"
wait_clean 1200
alive

step "phase 6: deep scrub"
for p in rbench ecpool rbd misc; do $C osd pool deep-scrub $p; done
sleep 240
$C health detail | grep -iE 'inconsistent|damaged|scrub err' || step "no scrub errors"
alive

step "phase 7: s3 via rgw"
timeout 3600 /home/dev/s3venv/bin/python /home/dev/hunt/s3load.py http://localhost:8100 3
alive

step "summary"
$C -s
$C crash ls 2>&1 | tail -5
step "HUNT DONE"
