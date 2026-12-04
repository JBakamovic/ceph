#!/bin/bash
# TSAN build of main + run all unit tests, reports per process in ~/tsan-reports
exec >> /home/dev/tsan-all.log 2>&1
step() { echo "== $(date '+%F %T') $*"; }
cd /home/dev/ceph
step "configure build-tsan"
BUILD_DIR=build-tsan ./do_cmake.sh -G Ninja -DWITH_CCACHE=ON -DWITH_MGR_DASHBOARD_FRONTEND=OFF \
  -DWITH_MANPAGE=OFF -DWITH_TSAN=ON -DALLOCATOR=libc > /home/dev/cmake-tsan.log 2>&1 || { step "FAILED configure"; exit 1; }
cd build-tsan
T=$(ninja -t targets all | grep -oE '^bin/unittest_[A-Za-z0-9_]+' | sort -u | sed 's|bin/||' | tr '\n' ' ')
step "building vstart + $(echo $T | wc -w) unittests"
ninja -k 0 -j16 vstart $T > /home/dev/build-tsan.log 2>&1
step "ninja exit=$? failed_targets=$(grep -c '^FAILED' /home/dev/build-tsan.log)"
df -h / | tail -1
export TSAN_OPTIONS="halt_on_error=0:second_deadlock_stack=1:history_size=4:log_path=/home/dev/tsan-reports/tsan"
R=$(ls bin | grep '^unittest_' | sed 's/^/^/; s/$/$/' | paste -sd'|')
step "running $(ls bin | grep -c '^unittest_') unittests (ctest -j12)"
ctest -j12 -R "$R" --timeout 3600 > /home/dev/tsan-ctest.log 2>&1
step "ctest exit=$?"
grep -E 'tests passed|^\s+[0-9]+ - ' /home/dev/tsan-ctest.log
step "report files: $(ls /home/dev/tsan-reports | wc -l)"
step "ALL DONE"
