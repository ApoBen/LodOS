#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Unit tests for native/flatpak-bwrap/lodos-bwrap-spawner.py (stdlib only)."""

from __future__ import annotations

import base64
import importlib.util
import os
import socket
import sys
import tempfile
import unittest
from pathlib import Path

SPAWNER = Path(__file__).resolve().parent / "lodos-bwrap-spawner.py"
GUEST_GAMECENTER = Path(__file__).resolve().parent.parent.parent / "guest" / "gamecenter"
if GUEST_GAMECENTER.is_dir():
    sys.path.insert(0, str(GUEST_GAMECENTER))


def load_module():
    spec = importlib.util.spec_from_file_location("lodos_bwrap_spawner", SPAWNER)
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


SP = load_module()


class GuestPathTests(unittest.TestCase):
    def test_guest_path_resolves_inside_rootfs(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = os.path.realpath(tmp)
            self.assertEqual(SP.guest_path(root, "/usr/bin/env"),
                             os.path.join(root, "usr", "bin", "env"))

    def test_guest_path_rejects_relative(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = os.path.realpath(tmp)
            with self.assertRaises(ValueError):
                SP.guest_path(root, "usr/bin")
            with self.assertRaises(ValueError):
                SP.guest_path(root, None)

    def test_guest_path_rejects_escape(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = os.path.realpath(tmp)
            with self.assertRaises(ValueError):
                SP.guest_path(root, "/../etc/passwd")


class PrepareOpTests(unittest.TestCase):
    def test_prepare_op_bind_is_noop(self):
        with tempfile.TemporaryDirectory() as tmp:
            # bind ops are expressed as proot -b flags; nothing is materialized.
            SP.prepare_op(tmp, {"t": "bind", "src": "/srv", "dest": "/nonexistent"})
            self.assertEqual(os.listdir(tmp), [])

    def test_prepare_op_dir_with_perms(self):
        with tempfile.TemporaryDirectory() as tmp:
            SP.prepare_op(tmp, {"t": "dir", "dest": "/run/app", "perms": 0o700})
            target = os.path.join(tmp, "run", "app")
            self.assertTrue(os.path.isdir(target))
            self.assertEqual(os.stat(target).st_mode & 0o777, 0o700)

    def test_prepare_op_file_decodes_base64(self):
        with tempfile.TemporaryDirectory() as tmp:
            payload = b"hello lodos"
            SP.prepare_op(tmp, {"t": "file", "dest": "/etc/config",
                                "data": base64.b64encode(payload).decode()})
            target = os.path.join(tmp, "etc", "config")
            with open(target, "rb") as fh:
                self.assertEqual(fh.read(), payload)
            self.assertEqual(os.stat(target).st_mode & 0o777, 0o600)

    def test_prepare_op_symlink(self):
        with tempfile.TemporaryDirectory() as tmp:
            SP.prepare_op(tmp, {"t": "symlink", "dest": "/lib", "target": "usr/lib"})
            link = os.path.join(tmp, "lib")
            self.assertTrue(os.path.islink(link))
            self.assertEqual(os.readlink(link), "usr/lib")

    def test_prepare_op_unknown_type(self):
        with tempfile.TemporaryDirectory() as tmp:
            with self.assertRaises(ValueError):
                SP.prepare_op(tmp, {"t": "mount", "dest": "/x"})


class ExactTests(unittest.TestCase):
    def _pair(self):
        a, b = socket.socketpair()
        self.addCleanup(a.close)
        self.addCleanup(b.close)
        return a, b

    def test_exact_reads_full_message(self):
        a, b = self._pair()
        b.sendall(b"ab")
        self.assertEqual(SP.exact(a, 2), b"ab")

    def test_exact_raises_on_short(self):
        a, b = self._pair()
        b.sendall(b"xy")
        b.shutdown(socket.SHUT_WR)
        with self.assertRaises(EOFError):
            SP.exact(a, 10)


if __name__ == "__main__":
    unittest.main(verbosity=2)