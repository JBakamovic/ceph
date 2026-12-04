#!/bin/bash
# RBD workload against a running sanitizer vstart cluster.
# Usage: rbd-phase.sh <build-dir> <report-dir>
set -u
B=$1
R=$2
exec >> "$R/hunt.log" 2>&1
cd "$B" || exit 1
export CEPH_CONF=$B/ceph.conf
step() { echo "== $(date '+%F %T') $*"; }
rbd() { timeout 900 "$B/bin/rbd" "$@" || step "FAILED: rbd $*"; }
alive() { step "daemons alive: $(pgrep -fc -- "-c $B/ceph.conf"), sanitizer reports with ERROR: $(grep -l 'ERROR:' $R/asan.* $R/tsan.* 2>/dev/null | wc -l)"; }

step "phase 3 (rerun): rbd"
timeout 120 bin/ceph osd pool ls | grep -qx rbd || timeout 120 bin/ceph osd pool create rbd 32
rbd pool init rbd
rbd create rbd/img --size 2G
rbd bench --io-type write --io-size 64K --io-total 512M --io-pattern rand rbd/img
rbd snap create rbd/img@s1
rbd snap protect rbd/img@s1
rbd clone rbd/img@s1 rbd/clone1
rbd bench --io-type write --io-size 16K --io-total 256M rbd/clone1
rbd flatten rbd/clone1
rbd snap create rbd/img@s2
rbd export-diff --from-snap s1 rbd/img@s2 "$R/img.diff"
rbd diff --from-snap s1 rbd/img@s2 | tail -1
rbd snap rollback rbd/img@s1
rbd resize rbd/img --size 3G
rbd resize rbd/img --size 1G --allow-shrink
rbd export rbd/clone1 "$R/clone1.raw"
rbd import "$R/clone1.raw" rbd/imported
A=$("$B/bin/rbd" export rbd/clone1 - 2>/dev/null | md5sum); I=$("$B/bin/rbd" export rbd/imported - 2>/dev/null | md5sum); E=$(printf "" | md5sum); if [ "$A" = "$I" ] && [ "$A" != "$E" ]; then step "export/import round-trip identical"; else step "FAILED: export/import differ or empty"; fi
rbd deep cp rbd/img rbd/deepcopy
rbd create rbd/ecimg --size 1G --data-pool ecpool
rbd bench --io-type readwrite --io-size 32K --io-total 512M rbd/ecimg
rbd migration prepare rbd/imported rbd/migrated
rbd migration execute rbd/migrated
rbd migration commit rbd/migrated
rbd group create rbd/grp
rbd group image add rbd/grp rbd/deepcopy
rbd group snap create rbd/grp@gs1
rbd group snap ls rbd/grp
rbd group image rm rbd/grp rbd/deepcopy
rbd trash mv rbd/deepcopy
rbd trash ls rbd
rbd du rbd/img
rm -f "$R/clone1.raw" "$R/img.diff"
alive
step "RBD PHASE DONE"
