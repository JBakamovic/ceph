#!/bin/bash
# Build unittest_rgw_lua in the TSAN tree from the current checkout, run it N
# times, and count TSAN reports in rgw_lua_background.cc.
# Usage: lua-ab.sh <label> <runs>
set -u
label=$1; runs=$2
out=/home/dev/lua-ab/$label
rm -rf "$out"; mkdir -p "$out"
cd /home/dev/ceph/build-tsan || exit 1
ninja -j16 unittest_rgw_lua > "$out/build.log" 2>&1 || { echo "$label: BUILD FAILED"; grep -E ' error' "$out/build.log" | head; exit 1; }
for i in $(seq 1 "$runs"); do
  TSAN_OPTIONS="exitcode=0:report_signal_unsafe=0:log_path=$out/tsan.$i" CEPH_LIB=$PWD/lib \
    timeout 1800 ./bin/unittest_rgw_lua > "$out/run.$i.out" 2>&1
  echo "run $i: $(grep -E '^\[  (PASSED|FAILED)' "$out/run.$i.out" | head -1) lua_background_races=$(cat "$out"/tsan.$i.* 2>/dev/null | grep -cE 'SUMMARY.*rgw_lua_background') all_races=$(cat "$out"/tsan.$i.* 2>/dev/null | grep -c '^SUMMARY')"
done
