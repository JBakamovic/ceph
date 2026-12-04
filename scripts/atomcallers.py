#!/usr/bin/env python3
"""Attribute samples in given leaf symbols to the first 'interesting' Ceph frames.
Usage: perf script | atomcallers.py <leafsym>..."""
import collections, re, sys
LEAVES = sys.argv[1:]
SKIP = re.compile(r'^(__aarch64|__|_?pthread|std::|operator|lll_|ceph::mutex_debug|ceph::spin_lock|ceph::spinlock::lock|ceph::atomic|boost::intrusive_ptr|intrusive_ptr|\[unknown\]|unknown|ceph::common::PerfCounters::(inc|tinc|set|dec)$|ceph::buffer::v15_2_0::ptr::(ptr|release|~ptr)$|mempool::pool_t::adjust_count$|Throttle::(put|get_or_fail|get)$)')
per_leaf = {l: collections.Counter() for l in LEAVES}; tot = collections.Counter(); block = []
def flush(b):
    if len(b) < 2: return
    frames = []
    for l in b[1:]:
        m = re.match(r'\s+[0-9a-f]+ (.+?)(\+0x[0-9a-f]+)? \((.*)\)$', l.rstrip())
        if m: frames.append(re.sub(r'\(.*', '', m.group(1)))
    if not frames: return
    leaf = next((L for L in LEAVES if frames[0].startswith(L)), None)
    if not leaf: return
    tot[leaf] += 1
    direct = next((f for f in frames[1:] if not f.startswith('__aarch64')), '?')
    ceph = [f for f in frames[1:] if not SKIP.match(f)][:2]
    per_leaf[leaf][(direct[:50], ' <- '.join(c[:60] for c in ceph))] += 1
for line in sys.stdin:
    if not line.strip(): flush(block); block = []
    elif not line.startswith('unwind'): block.append(line)
flush(block)
for L in LEAVES:
    n = tot[L]
    print(f"### {L}: {n} samples")
    for (d, c), k in per_leaf[L].most_common(7):
        print(f"  {100*k/max(n,1):5.1f}%  [{d}]  {c}")
