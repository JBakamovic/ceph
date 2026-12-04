#!/bin/bash
exec >> /home/dev/rel-build.log 2>&1
step() { echo "== $(date '+%F %T') $*"; }
cd /home/dev/ceph
step "configure build-rel (RelWithDebInfo)"
[ -f build-rel/build.ninja ] || BUILD_DIR=build-rel ./do_cmake.sh -G Ninja -DCMAKE_BUILD_TYPE=RelWithDebInfo -DWITH_CCACHE=ON \
  -DWITH_MGR_DASHBOARD_FRONTEND=OFF -DWITH_MANPAGE=OFF > /home/dev/cmake-rel.log 2>&1 || { step "FAILED configure"; exit 1; }
cd build-rel
T="vstart radosgw rbd"
for t in ceph_perf_msgr_server ceph_perf_msgr_client unittest_bufferlist unittest_crc32c ceph_bench_log; do
  ninja -t targets all | grep -q "^bin/$t:" && T="$T $t"
done
step "building: $T"
ninja -j15 $T > /home/dev/build-rel-ninja.log 2>&1
step "ninja exit=$?"
step "REL BUILD DONE"
