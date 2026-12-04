#!/usr/bin/env python3
"""Keep-alive GET latency with a forced MSS. Usage: msslat.py <mss> <sizes...>"""
import socket, statistics, sys, time
mss = int(sys.argv[1]); sizes = [int(s) for s in sys.argv[2:]]
def conn():
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    s.setsockopt(socket.IPPROTO_TCP, socket.TCP_MAXSEG, mss)
    s.connect(("127.0.0.1", 8300)); return s
def get(s, path):
    s.sendall(f"GET {path} HTTP/1.1\r\nHost: localhost\r\n\r\n".encode())
    buf = b""
    while b"\r\n\r\n" not in buf: buf += s.recv(65536)
    head, body = buf.split(b"\r\n\r\n", 1)
    n = int([l.split(b":")[1] for l in head.split(b"\r\n") if l.lower().startswith(b"content-length")][0])
    while len(body) < n: body += s.recv(65536)
out = []
for size in sizes:
    s = conn(); lat = []
    for i in range(60):
        t = time.perf_counter(); get(s, f"/pub/s{size}"); lat.append((time.perf_counter() - t) * 1000)
    s.close(); out.append(f"{size}B:{statistics.median(lat[5:]):.1f}ms")
print(f"mss={mss}: " + "  ".join(out))
