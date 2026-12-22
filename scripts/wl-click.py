#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Clicks once in a wlroots compositor: wl-click.py <wayland socket> <x> <y> <width> <height> (zwlr_virtual_pointer_v1)."""
import socket
import struct
import sys
import time

path, x, y, w, h = sys.argv[1], *map(int, sys.argv[2:6])
s = socket.socket(socket.AF_UNIX)
s.settimeout(5)
s.connect(path)


def send(obj, op, *args):
    body = b""
    for a in args:
        if isinstance(a, str):
            b = a.encode() + b"\0"
            body += struct.pack("<I", len(b)) + b + b"\0" * (-len(b) % 4)
        else:
            body += struct.pack("<I", a)
    s.sendall(struct.pack("<II", obj, (8 + len(body)) << 16 | op) + body)


def recv(n):
    out = b""
    while len(out) < n:
        part = s.recv(n - len(out))
        if not part:
            sys.exit("compositor closed the connection")
        out += part
    return out


def sync(callback, on_event):
    """Handles events until the compositor has processed everything sent so far."""
    send(1, 0, callback)
    while True:
        obj, word = struct.unpack("<II", recv(8))
        body = recv((word >> 16) - 8)
        if obj == callback:
            return
        if obj == 1 and word & 0xFFFF == 0:
            sys.exit(f"protocol error: {body!r}")
        on_event(obj, word & 0xFFFF, body)


globals_ = {}


def on_event(obj, op, body):
    if obj == 2 and op == 0:
        name, size = struct.unpack("<II", body[:8])
        globals_[body[8 : 8 + size - 1].decode()] = name


send(1, 1, 2)  # get_registry
sync(3, on_event)
iface = "zwlr_virtual_pointer_manager_v1"
if iface not in globals_:
    sys.exit(f"{iface} is not offered")
send(2, 0, globals_[iface], iface, 1, 4)  # bind as object 4
send(4, 0, 0, 5)  # create_virtual_pointer (no seat) as object 5
ms = lambda: int(time.monotonic() * 1000) & 0xFFFFFFFF
send(5, 1, ms(), x, y, w, h)  # motion_absolute
send(5, 4)  # frame
sync(6, on_event)
time.sleep(0.3)
for pressed in (1, 0):
    send(5, 2, ms(), 0x110, pressed)  # BTN_LEFT
    send(5, 4)
    sync(8 - pressed, on_event)
    time.sleep(0.1)
