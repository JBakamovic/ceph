#!/usr/bin/env python3
"""Classify try_to_wake_up samples by kernel path. Usage: perf script -i X | wakeclass.py"""
import collections, sys
cnt = collections.Counter(); who = collections.Counter(); total = 0; block = []
def flush(b):
    global total
    if not b or b[0].startswith('unwind'): return
    total += 1
    frames = [l.split()[1] if len(l.split()) > 1 else '' for l in b[1:]]
    if not frames or not frames[0].startswith('try_to_wake_up'): return
    f = ' '.join(frames)
    if 'futex_wake' in f: k = 'futex wake (cond notify / mutex unlock)'
    elif 'eventfd_write' in f: k = 'eventfd write (EventCenter::wakeup)'
    elif 'pipe_write' in f: k = 'pipe write (EventCenter::wakeup)'
    elif 'sock_def_readable' in f or 'tcp_' in f: k = 'TCP data arrival wakes reader'
    elif 'hrtimer' in f: k = 'timer expiry (timed wait)'
    else: k = 'other: ' + ' <- '.join(x.split('+')[0] for x in frames[1:5])
    cnt[k] += 1
    who[(b[0].split()[0].rstrip('0123456789-') or b[0].split()[0], k.split(' (')[0])] += 1
for line in sys.stdin:
    if line.strip() == '':
        flush(block); block = []
    else:
        block.append(line)
flush(block)
w = sum(cnt.values())
print(f"samples={total}  in try_to_wake_up={w} ({100*w/total:.1f}%)")
for k, n in cnt.most_common(8): print(f"  {100*n/w:5.1f}%  {k}")
print('  by waking thread:')
for (t, k), n in who.most_common(6): print(f"    {100*n/w:5.1f}%  {t:16s} {k}")
