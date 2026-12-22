#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""HTTP proxy that loses the network after a byte budget: cut-proxy.py PORTFILE BYTES cut|stall COUNTFILE
cut = connections are closed at once, stall = they stay open and silent. BYTES -1 = never."""
import socket, sys, threading, time
from urllib.parse import urlsplit

portfile, budget, mode, countfile = sys.argv[1], int(sys.argv[2]), sys.argv[3], sys.argv[4]
lock = threading.Lock(); total = 0

def lost(): return 0 <= budget <= total

def end(*socks):
    if mode == "stall": time.sleep(3600)
    for s in socks: s.close()

def pump(src, dst):
    global total
    try:
        while True:
            data = src.recv(65536)
            if not data: break
            with lock:
                total += len(data)
                open(countfile, "w").write(str(total))
            if lost(): return end(src, dst)
            dst.sendall(data)
    except OSError: pass
    for s in (src, dst):
        try: s.shutdown(socket.SHUT_RDWR)
        except OSError: pass

def serve(c):
    try:
        if lost(): return end(c)
        head = b""
        while b"\r\n\r\n" not in head:
            d = c.recv(65536)
            if not d: return c.close()
            head += d
        method, url, _ = head.split(b"\r\n", 1)[0].decode().split(" ", 2)
        if method == "CONNECT":
            host, port = url.rsplit(":", 1); first = b""
        else:
            # one upstream connection for each client connection: fine for apt, which has one per host
            u = urlsplit(url); host, port, first = u.hostname, u.port or 80, head
        up = socket.create_connection((host, int(port)), 20); up.settimeout(None)
        if method == "CONNECT": c.sendall(b"HTTP/1.1 200 OK\r\n\r\n")
        else: up.sendall(first)
        threading.Thread(target=pump, args=(up, c), daemon=True).start()
        while True:
            d = c.recv(65536)
            if not d: break
            up.sendall(d)
        up.shutdown(socket.SHUT_WR)
    except OSError: c.close()

s = socket.create_server(("127.0.0.1", 0), backlog=64)
open(portfile, "w").write(str(s.getsockname()[1]))
while True:
    threading.Thread(target=serve, args=(s.accept()[0],), daemon=True).start()
