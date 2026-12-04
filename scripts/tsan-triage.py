#!/usr/bin/env python3
"""Group TSAN reports from a vstart hunt by process and by location, and tag
known categories. Usage: tsan-triage.py <report-dir>"""
import collections
import glob
import os
import re
import sys

d = sys.argv[1]
PROC = [  # (label, regex on a stack frame that identifies the process' main)
    ("ceph-osd", r"src/ceph_osd\.cc"), ("ceph-mon", r"src/ceph_mon\.cc"),
    ("ceph-mgr", r"src/mgr/|ceph_mgr\.cc"), ("radosgw", r"src/rgw/rgw_main\.cc|radosgw\.cc"),
    ("rados-cli", r"src/tools/rados/"), ("rbd-cli", r"src/tools/rbd/"),
    ("ceph-cli(py)", r"pybind|cython|_rados"), ("radosgw-admin", r"radosgw_admin|rgw_admin\.cc"),
    ("other-tool", r"src/tools/|ceph_authtool|monmaptool|ceph_conf"),
]
KNOWN = [  # (category, regex on SUMMARY location) -- triaged earlier
    ("benign: mempool get_pool pool_index (fix on wip-tsan-startup-races)", r"mempool\.(cc|h)|pool_allocator|reassign_to_mempool"),
    ("benign: perf counters published before set (fix on wip-tsan-startup-races)", r"perf_counters\.cc|stl_vector\.h:993|ceph_context\.cc:10[5-7]\d|_refresh_perf_values"),
    ("debug-only: mutex_debug/lockdep bookkeeping", r"mutex_debug\.cc|lockdep\.cc"),
    ("false positive: libaio handoff (kernel orders it)", r"KernelDevice\.cc|blk/aio/aio\.cc|TransContext::(get|set)_state|BlueStore\.cc:1422|list_node\.hpp:60|atomic_base\.h:406"),
    ("design: legacy config values updated in place", r"common/config\.cc|MonClient\.cc:1124"),
    ("stop flag: plain bool (AdminSocket/KernelDevice/Worker::done)", r"admin_socket\.cc:1145|Stack\.cc:165|Stack\.cc:46\b"),
    ("third-party: boost::statechart static event id", r"Scrub::|scrub_machine\.h|statechart"),
    ("benign stats: cache/load-average counters read without lock", r"_get_used_bytes|osd_scrub\.cc:(28|30)\d"),
    ("heartbeat grace fields: plain timespan written by 2 threads", r"HeartbeatMap\.cc:1(01|08)"),
    ("third-party: rocksdb memtable (needs rocksdb TSAN annotations)", r"src/rocksdb/"),
    ("messenger: ProtocolV2 state read under write_lock", r"ProtocolV2\.cc"),
    ("messenger: fault-injection flags (blackhole/congestion)", r"is_blackhole|inject_network_congestion|Connection\.cc:13\b"),
]

by_proc = collections.Counter()
by_loc = collections.Counter()
loc_proc = collections.defaultdict(collections.Counter)
loc_example = {}
for f in sorted(glob.glob(os.path.join(d, "tsan.*"))):
    text = open(f, errors="replace").read()
    reports = text.split("WARNING: ThreadSanitizer:")[1:]
    if not reports:
        continue
    proc = next((lbl for lbl, rx in PROC if re.search(rx, text)), "unknown")
    for r in reports:
        m = re.search(r"^SUMMARY: ThreadSanitizer: (.*)$", r, re.M)
        if not m:
            continue
        loc = re.sub(r"/home/dev/ceph/|/usr/include/c\+\+/14/|\(BuildId: [0-9a-f]+\)", "", m.group(1)).strip()
        loc = re.sub(r"\(build-tsan/bin/[^)]+\+0x[0-9a-f]+\)\s*", "", loc)
        by_proc[proc] += 1
        by_loc[loc] += 1
        loc_proc[loc][proc] += 1
        loc_example.setdefault(loc, f)

total = sum(by_loc.values())
print(f"files: {len(glob.glob(os.path.join(d, 'tsan.*')))}  reports: {total}")
print("\nreports by process:")
for p, n in by_proc.most_common():
    print(f"  {n:7d}  {p}")

cat_count = collections.Counter()
unknown = []
for loc, n in by_loc.items():
    cat = next((c for c, rx in KNOWN if re.search(rx, loc)), None)
    if cat:
        cat_count[cat] += n
    else:
        unknown.append((n, loc))
print("\nknown categories:")
for c, n in cat_count.most_common():
    print(f"  {n:7d}  {c}")
print(f"\nNOT YET TRIAGED ({sum(n for n, _ in unknown)} reports, {len(unknown)} locations):")
for n, loc in sorted(unknown, reverse=True)[:40]:
    procs = ",".join(f"{p}:{c}" for p, c in loc_proc[loc].most_common(3))
    print(f"  {n:6d}  {loc[:110]}  [{procs}]  e.g. {os.path.basename(loc_example[loc])}")
