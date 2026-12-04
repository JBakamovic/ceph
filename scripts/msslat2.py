#!/usr/bin/env python3
"""Keep-alive latency for arbitrary GET paths with a forced MSS. Usage: msslat2.py <mss> <path...>"""
import socket, statistics, sys, time
mss = int(sys.argv[1])
def get(s, path):
    s.sendall(f"GET {path} HTTP/1.1\r\nHost: localhost\r\n\r\n".encode())
    buf = b""
    while b"\r\n\r\n" not in buf: buf += s.recv(65536)
    head, body = buf.split(b"\r\n\r\n", 1)
    status = head.split(b" ")[1].decode()
    cl = [l.split(b":")[1] for l in head.split(b"\r\n") if l.lower().startswith(b"content-length")]
    if cl:
        n = int(cl[0])
        while len(body) < n: body += s.recv(65536)
    else:  # chunked: read until terminating chunk
        while not body.endswith(b"0\r\n\r\n"): body += s.recv(65536)
    return status
for path in sys.argv[2:]:
    s = socket.socket(); s.setsockopt(socket.IPPROTO_TCP, socket.TCP_MAXSEG, mss); s.connect(("127.0.0.1", 8300))
    lat = []
    for i in range(40):
        t = time.perf_counter(); st = get(s, path); lat.append((time.perf_counter() - t) * 1000)
    s.close()
    print(f"  {path:28s} HTTP {st}: median {statistics.median(lat[5:]):.1f} ms")
