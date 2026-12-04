#!/usr/bin/env python3
"""Check beast request_timeout behavior against a running radosgw on :8300."""
import socket, time
def closed_after(sock, limit=10):
    t = time.monotonic(); sock.settimeout(limit)
    try:
        while sock.recv(65536): pass
    except socket.timeout:
        return None
    return time.monotonic() - t
# 1. partial header, then silence
s = socket.create_connection(("127.0.0.1", 8300)); s.sendall(b"GET /pub/o7 HTTP/1.1\r\nHost: x\r\n")
print(f"  partial header: closed after {closed_after(s)}")
# 2. complete request, then idle keep-alive
s = socket.create_connection(("127.0.0.1", 8300)); s.sendall(b"GET /pub/o7 HTTP/1.1\r\nHost: x\r\n\r\n")
s.settimeout(5); data = b""
while b"\r\n\r\n" not in data: data += s.recv(65536)
t0 = time.monotonic(); s.settimeout(10)
try:
    while True:
        b = s.recv(65536)
        if not b: break
except socket.timeout:
    pass
print(f"  idle keep-alive after response: closed after {time.monotonic() - t0:.2f}s")
# 3. slow but steady sender: one header line every 0.5s for 6s (> timeout overall)
s = socket.create_connection(("127.0.0.1", 8300)); s.sendall(b"GET /pub/o7 HTTP/1.1\r\n")
ok = True
for i in range(12):
    time.sleep(0.5)
    try: s.sendall(f"X-H{i}: v\r\n".encode())
    except OSError: ok = False; break
try:
    s.sendall(b"Host: x\r\n\r\n"); s.settimeout(5); r = s.recv(65536)
    status = r.split(b"\r\n", 1)[0].decode() if r else "connection closed"
except OSError as e:
    status = f"error {e}"
print(f"  slow steady sender (6s total, 0.5s gaps): {status}")
