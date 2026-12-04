#!/usr/bin/env python3
"""Per-symbol cycles per op diff. Usage: percyc2.py <dirA> <dirB> [--sort dso,sym|comm]  (dirs have osd.data, osd.stat, ops)"""
import re, subprocess, sys
key = sys.argv[3] if len(sys.argv) > 3 else "sym"
def load(d):
    cyc = float([l.split(',')[0] for l in open(f"{d}/osd.stat") if ',cycles' in l][0])
    n = int(open(f"{d}/ops").read())
    rep = subprocess.run(["perf", "report", "-i", f"{d}/osd.data", "--no-children", "--sort", key, "-g", "none", "--stdio"],
                         capture_output=True, text=True).stdout
    out = {}
    for l in rep.splitlines():
        m = re.match(r"\s+([0-9.]+)%\s+(.*)", l)
        if m:
            s = re.sub(r"\(.*", "", m.group(2)).strip()
            s = re.sub(r"^\[[.k]\]\s+", "", s)[:72]
            out[s] = out.get(s, 0) + float(m.group(1)) / 100 * cyc / n
    return cyc / n, out
ta, a = load(sys.argv[1]); tb, b = load(sys.argv[2])
print(f"cycles/op: A={ta:,.0f}  B={tb:,.0f}  delta={tb-ta:+,.0f} ({100*(tb-ta)/ta:+.0f}%)")
rows = sorted(set(a) | set(b), key=lambda s: -(b.get(s, 0) - a.get(s, 0)))
print(f"{'':72s} {'A':>8s} {'B':>8s} {'delta':>8s}")
for s in rows[:24]:
    print(f"{s:72s} {a.get(s,0):8,.0f} {b.get(s,0):8,.0f} {b.get(s,0)-a.get(s,0):+8,.0f}")
print("... biggest decreases:")
for s in rows[-4:]:
    print(f"{s:72s} {a.get(s,0):8,.0f} {b.get(s,0):8,.0f} {b.get(s,0)-a.get(s,0):+8,.0f}")
