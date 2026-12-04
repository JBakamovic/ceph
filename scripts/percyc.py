#!/usr/bin/env python3
"""Compare two perf profiles as cycles per message per symbol.
Usage: percyc.py <dirA> <dirB>   (each has server.data, server.stat, client.out with 'run time')"""
import re, subprocess, sys
def load(d):
    cyc = float([l.split(',')[0] for l in open(f"{d}/server.stat") if ',cycles,' in l][0])
    n = 16 * 12500
    rep = subprocess.run(["perf", "report", "-i", f"{d}/server.data", "--no-children", "--sort", "sym", "--stdio"],
                         capture_output=True, text=True).stdout
    out = {}
    for l in rep.splitlines():
        m = re.match(r"\s+([0-9.]+)%\s+\[[.k]\]\s+(.*)", l)
        if m:
            sym = re.sub(r"\(.*", "", m.group(2)).strip()[:70]
            out[sym] = out.get(sym, 0) + float(m.group(1)) / 100 * cyc / n
    return cyc / n, out
ta, a = load(sys.argv[1]); tb, b = load(sys.argv[2])
print(f"total cycles/msg: A={ta:,.0f}  B={tb:,.0f}  delta={tb-ta:+,.0f}")
rows = sorted(set(a) | set(b), key=lambda s: -(b.get(s, 0) - a.get(s, 0)))
print(f"{'symbol':70s} {'A':>9s} {'B':>9s} {'delta':>9s}")
for s in rows[:22]:
    print(f"{s:70s} {a.get(s,0):9,.0f} {b.get(s,0):9,.0f} {b.get(s,0)-a.get(s,0):+9,.0f}")
