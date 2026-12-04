#!/usr/bin/env python3
"""For samples inside futex_wake/try_to_wake_up, report the first Ceph-level user frames.
Usage: perf script -i X | futexcallers.py"""
import collections, re, sys
SKIP = re.compile(r'^(__|_?pthread|futex|syscall|std::|lll_|__lll|_M_|operator|ceph::mutex_debug|unknown|\[unknown\])')
cnt = collections.Counter(); hit = 0; block = []
def flush(b):
    global hit
    if len(b) < 2: return
    frames = []
    for l in b[1:]:
        m = re.match(r'\s+[0-9a-f]+ (.+?)(\+0x[0-9a-f]+)? \((.*)\)$', l.rstrip())
        if m: frames.append((m.group(1), m.group(3)))
    if not any(f[0].startswith(('futex_wake', 'try_to_wake_up')) for f in frames[:6]): return
    hit += 1
    user = [re.sub(r'\(.*', '', f[0]) for f in frames if 'kernel' not in f[1]]
    ceph = [u for u in user if not SKIP.match(u)][:3]
    cnt[' <- '.join(ceph) or '(no ceph frame) ' + ' <- '.join(user[:3])] += 1
for line in sys.stdin:
    if not line.strip():
        flush(block); block = []
    elif not line.startswith('unwind'):
        block.append(line)
flush(block)
print(f"wakeup samples: {hit}")
for k, n in cnt.most_common(14):
    print(f"  {100*n/hit:5.1f}%  {k[:170]}")
