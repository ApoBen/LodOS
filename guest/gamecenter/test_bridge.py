#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Unit tests for lodos_gamecenter/bridge.py (stdlib unittest, tempfile sockets only)."""

from __future__ import annotations

import importlib.util
import json
import os
import socket
import sys
import tempfile
import threading
import unittest
from pathlib import Path

GC_DIR = Path(__file__).resolve().parent
if str(GC_DIR) not in sys.path:
    sys.path.insert(0, str(GC_DIR))

# bridge.py uses relative imports (.schema, .store), so import it as part of
# the lodos_gamecenter package, loaded by file path.
BRIDGE_PY = GC_DIR / "lodos_gamecenter" / "bridge.py"
_spec = importlib.util.spec_from_file_location("lodos_gamecenter.bridge", BRIDGE_PY)
assert _spec and _spec.loader
bridge = importlib.util.module_from_spec(_spec)
sys.modules.setdefault("lodos_gamecenter", importlib.import_module("lodos_gamecenter"))
_spec.loader.exec_module(bridge)


class ValidateExePathTests(unittest.TestCase):
    def test_valid_paths_are_normalized(self) -> None:
        self.assertEqual(
            bridge.validate_exe_path("/sdcard/games//bin/run.sh"),
            "/sdcard/games/bin/run.sh",
        )
        self.assertEqual(
            bridge.validate_exe_path("/data/user/0/org.lodos.app/files/game.apk"),
            "/data/user/0/org.lodos.app/files/game.apk",
        )
        # surrounding whitespace is stripped before validation
        self.assertEqual(
            bridge.validate_exe_path("  /sdcard/games/run.sh  "),
            "/sdcard/games/run.sh",
        )

    def test_own_storage_of_a_test_build_is_allowed_and_look_alikes_are_not(self) -> None:
        for root in ("/data/user/0", "/data/data"):
            for package in ("org.lodos.app", "org.lodos.app.sdk36"):
                for folder in ("files", "Steam"):
                    exe = f"{root}/{package}/{folder}/steamapps/common/Game/AI.exe"
                    self.assertEqual(bridge.validate_exe_path(exe), exe)
        for bad in (
            "/data/data/org.lodos.app.sdk36/cache/a.exe",
            "/data/data/org.lodos.app.sdk36.x/files/a.exe",
            "/data/data/org.lodos.apple/files/a.exe",
            "/data/data/orgxlodos.app/files/a.exe",
            "/data/data/com.other/org.lodos.app/files/a.exe",
            "/data/data/org.lodos.app.sdk36/files/../../com.other/a.exe",
            "/data/user/10/org.lodos.app/files/a.exe",
            "/data/data/org.lodos.app.sdk36/files",
            "/tmp/sdcard/a.exe",
        ):
            with self.assertRaises(bridge.BridgeError, msg=bad):
                bridge.validate_exe_path(bad)

    def test_rejects_traversal_relative_and_nul(self) -> None:
        with self.assertRaises(bridge.BridgeError):
            bridge.validate_exe_path("games/run.sh")  # relative
        with self.assertRaises(bridge.BridgeError):
            bridge.validate_exe_path("/sdcard/games/../etc/passwd")  # traversal
        with self.assertRaises(bridge.BridgeError):
            bridge.validate_exe_path("/sdcard/game\0.sh")  # NUL byte
        with self.assertRaises(bridge.BridgeError):
            bridge.validate_exe_path("   ")  # empty
        with self.assertRaises(bridge.BridgeError):
            bridge.validate_exe_path("/tmp/run.sh")  # outside allowed roots


class BuildBridgeRequestTests(unittest.TestCase):
    def test_fields_name_args_and_appid(self) -> None:
        req = bridge.build_bridge_request(
            exe="/sdcard/g//run.sh",
            profile_payload={"profile": {"resolution": "1920x1080"}, "env": {"A": "1"}},
            name="  My Game  ",
            args=["--flag", 7],
            steam_appid=42,
        )
        self.assertEqual(req["exe"], "/sdcard/g/run.sh")
        self.assertEqual(req["name"], "My Game")
        self.assertEqual(req["args"], ["--flag", "7"])
        self.assertEqual(req["profile"], {"resolution": "1920x1080"})
        self.assertEqual(req["env"], {"A": "1"})
        self.assertEqual(req["steam_appid"], 42)
        self.assertEqual(req["source"], "lodos-gamecenter")

    def test_defaults_and_nul_argument(self) -> None:
        req = bridge.build_bridge_request(
            exe="/sdcard/games/run.sh", profile_payload={}
        )
        self.assertEqual(req["name"], "run.sh")  # falls back to basename
        self.assertEqual(req["args"], [])
        self.assertNotIn("steam_appid", req)  # appid 0 omitted
        self.assertEqual(req["profile"], {})
        self.assertEqual(req["env"], {})

        with self.assertRaises(bridge.BridgeError):
            bridge.build_bridge_request(
                exe="/sdcard/games/run.sh",
                profile_payload={},
                args=["ok", "bad\0arg"],
            )


class SendLaunchRequestTests(unittest.TestCase):
    def _serve(self, server_sock: socket.socket, response: bytes) -> dict:
        """Accept one connection, write response, record what was received."""
        received: dict = {}

        def run() -> None:
            conn, _ = server_sock.accept()
            with conn:
                received["data"] = conn.recv(65536)
                conn.sendall(response)

        t = threading.Thread(target=run, daemon=True)
        t.start()
        return received, t

    def test_roundtrip_and_errors(self) -> None:
        req = bridge.build_bridge_request(exe="/sdcard/g/run.sh", profile_payload={})

        # Missing socket -> BridgeError before connecting.
        with tempfile.TemporaryDirectory() as td:
            missing = os.path.join(td, "nope.sock")
            with self.assertRaises(bridge.BridgeError):
                bridge.send_launch_request(req, socket_path=missing, timeout_s=2.0)

        # Successful roundtrip over a unix socket in a temp dir.
        with tempfile.TemporaryDirectory() as td:
            sock_path = os.path.join(td, "launch.sock")
            srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            srv.bind(sock_path)
            srv.listen(1)
            try:
                received, t = self._serve(srv, json.dumps({"ok": True}).encode() + b"\n")
                resp = bridge.send_launch_request(req, socket_path=sock_path, timeout_s=5.0)
                t.join(timeout=5.0)
                self.assertTrue(resp["ok"])
                sent = json.loads(received["data"].decode())
                self.assertEqual(sent["exe"], "/sdcard/g/run.sh")
            finally:
                srv.close()

        # Host rejects -> BridgeError with the host's error message.
        with tempfile.TemporaryDirectory() as td:
            sock_path = os.path.join(td, "launch.sock")
            srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            srv.bind(sock_path)
            srv.listen(1)
            try:
                _recv, t = self._serve(srv, json.dumps({"ok": False, "error": "no exe"}).encode() + b"\n")
                with self.assertRaises(bridge.BridgeError) as ctx:
                    bridge.send_launch_request(req, socket_path=sock_path, timeout_s=5.0)
                t.join(timeout=5.0)
                self.assertIn("no exe", str(ctx.exception))
            finally:
                srv.close()


class SteamRecordsTests(unittest.TestCase):
    def test_valid_and_invalid_items(self) -> None:
        items = [
            {"appid": 1, "name": "Half-Life", "installed": True},
            {"appid": 2, "name": "No Exe Field", "exe": "/sdcard/hl2.sh"},
            {"name": "missing appid"},  # skipped (KeyError)
            {"appid": "x", "name": "bad appid"},  # skipped (ValueError)
        ]
        records = bridge.steam_records(items)
        self.assertEqual([r.id for r in records], ["steam:1", "steam:2"])
        self.assertEqual(records[0].name, "Half-Life")
        self.assertEqual(records[0].steam_appid, 1)
        self.assertEqual(records[1].exe, "/sdcard/hl2.sh")
        # default_installed applies when the key is absent (item 2)
        self.assertTrue(records[1].installed)


class SteamPollDelayTest(unittest.TestCase):
    def test_reads_again_until_the_list_stayed_the_same(self) -> None:
        from lodos_gamecenter.bridge import steam_poll_delay

        delays = [steam_poll_delay(n) for n in range(25)]
        self.assertEqual(delays[0], 3)
        self.assertEqual(delays[-1], 0)
        self.assertGreater(sum(delays), 300)


if __name__ == "__main__":
    unittest.main(verbosity=2)