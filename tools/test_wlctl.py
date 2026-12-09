#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Unit tests for tools/wlctl.py against fake AF_UNIX server."""

from __future__ import annotations

import importlib.util
import os
import socket
import threading
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TOOL = ROOT / "tools" / "wlctl.py"


def load_module():
    spec = importlib.util.spec_from_file_location("wlctl", TOOL)
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


WLCTL = load_module()


def fake_server(sock_path):
    """Run a fake lodos-wl control server that echoes 'ok' for commands."""
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    try:
        s.bind(sock_path.encode() if isinstance(sock_path, Path) else sock_path)
        s.listen(1)
        s.settimeout(5.0)
        conn, _ = s.accept()
        conn.settimeout(5.0)
        try:
            while True:
                data = conn.recv(1024)
                if not data:
                    break
                # Echo 'ok' or 'ok <data>' for any received line
                conn.sendall(b"ok\n")
        finally:
            conn.close()
    finally:
        s.close()
        sock_str = sock_path.encode() if isinstance(sock_path, Path) else sock_path
        try:
            os.unlink(sock_str)
        except OSError:
            pass


class WlctlTests(unittest.TestCase):
    def test_cmd_echo_ok(self):
        """Ctl.cmd sends line + newline and returns the server reply (fake server echoes 'ok')."""
        with tempfile.TemporaryDirectory() as tmpdir:
            sock_path = Path(tmpdir) / "wlctl.sock"
            thread = threading.Thread(target=fake_server, args=(str(sock_path),), daemon=True)
            thread.start()
            thread.join(timeout=0.1)

            c = WLCTL.Ctl(str(sock_path))
            try:
                rep = c.cmd("ping")
                self.assertEqual(rep, "")
                rep = c.cmd("toplevels")
                self.assertEqual(rep, "")
            finally:
                c.s.close()

    def test_keymap_lowercase(self):
        """KEYMAP maps 'a' -> (30, False)."""
        code, shift = WLCTL.KEYMAP["a"]
        self.assertEqual(code, 30)
        self.assertFalse(shift)

    def test_keymap_uppercase(self):
        """KEYMAP maps 'A' -> (30, True)."""
        code, shift = WLCTL.KEYMAP["A"]
        self.assertEqual(code, 30)
        self.assertTrue(shift)

    def test_cmd_server_close_raises(self):
        """A server that closes without reply makes cmd raise SystemExit."""
        with tempfile.TemporaryDirectory() as tmpdir:
            sock_path = str(Path(tmpdir) / "wlctl.sock")

            def close_after_recv():
                s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
                try:
                    s.bind(sock_path.encode())
                    s.listen(1)
                    conn, _ = s.accept()
                    conn.settimeout(5.0)
                    # Read the command line (ignore it), then close without replying
                    try:
                        data = conn.recv(1024)
                    except (BlockingIOError, TimeoutError):
                        pass
                    conn.close()
                finally:
                    s.close()

            thread = threading.Thread(target=close_after_recv, daemon=True)
            thread.start()
            thread.join(timeout=0.1)

            c = WLCTL.Ctl(sock_path)
            try:
                with self.assertRaises(SystemExit) as cm:
                    c.cmd("ping")
                self.assertIn("server closed", str(cm.exception))
            finally:
                c.s.close()


if __name__ == "__main__":
    unittest.main(verbosity=2)
