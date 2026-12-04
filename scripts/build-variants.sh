#!/bin/bash
# Build ceph-osd for main, fix1, fix1+2 and keep copies. Runs from a systemd unit.
exec > /home/dev/hunt/build-variants.log 2>&1
step() { echo "== $(date '+%F %T') $*"; }
cd /home/dev/ceph
step "reconfigure: ENABLE_GIT_VERSION=OFF (same version string for every variant)"
( cd build-rel && cmake -DENABLE_GIT_VERSION=OFF . > /home/dev/hunt/cmake-nogitver.log 2>&1 ) || { step "FAILED cmake"; exit 1; }
for v in main:179b4aeed12 fix1:6769b833814 fix12:8843ea9cbd6; do
  name=${v%%:*}; rev=${v#*:}
  git -c advice.detachedHead=false checkout -q $rev || { step "FAILED checkout $rev"; exit 1; }
  step "building $name ($rev)"
  ( cd build-rel && taskset -c 0-14 ninja -j15 ceph-osd $( [ "$name" = fix12 ] && echo ceph-mon ceph-mgr ) > /home/dev/hunt/build-$name.log 2>&1 ) || { step "FAILED build $name"; exit 1; }
  cp build-rel/bin/ceph-osd /home/dev/hunt/ceph-osd.$name
  step "built $name: $(md5sum < /home/dev/hunt/ceph-osd.$name | cut -c1-12) version=$(strings /home/dev/hunt/ceph-osd.$name | grep -m1 -oE 'ceph version [^ ]+')"
done
git checkout -q wip-osd-read-scaling
step "VARIANTS DONE"
