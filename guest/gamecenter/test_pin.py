# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Tests for the Android pin flow (T478): pin request shape, desktop lookup, icon resolution, CLI."""

from __future__ import annotations

import os
import base64
import json
import socket
import subprocess
import sys
import tempfile
import threading
import unittest
from unittest import mock
from pathlib import Path

GC_DIR = Path(__file__).resolve().parent
if str(GC_DIR) not in sys.path:
    sys.path.insert(0, str(GC_DIR))

from lodos_gamecenter.bridge import BridgeError, send_pin_request  # noqa: E402
from lodos_gamecenter.pin import find_desktop_file, read_desktop_entry, resolve_icon_png  # noqa: E402

PNG_1x1 = (
    b"\x89PNG\r\n\x1a\n" + b"\x00\x00\x00\rIHDR" + b"\x00\x00\x00\x01" + b"\x00\x00\x00\x01"
    + b"\x08\x06\x00\x00\x00" + b"\x00" * 16
)


def _serve_once(sock_path: str, reply: bytes, out: dict) -> threading.Thread:
    srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    srv.bind(sock_path)
    srv.listen(1)

    def _run() -> None:
        conn, _ = srv.accept()
        with conn, srv:
            buf = b""
            while chunk := conn.recv(65536):
                buf += chunk
            out["raw"] = buf
            conn.sendall(reply)

    t = threading.Thread(target=_run, daemon=True)
    t.start()
    return t


class SendPinRequestTests(unittest.TestCase):
    def test_request_shape_and_reply(self) -> None:
        with tempfile.TemporaryDirectory(dir="/tmp") as d:
            sock = str(Path(d) / "pin.sock")
            out: dict = {}
            t = _serve_once(sock, b'{"ok": true, "pinned": "steam:1"}\n', out)
            resp = send_pin_request("Hades", "game", steam_appid=1145360, icon_png=PNG_1x1, socket_path=sock)
            t.join(5)
        self.assertEqual(resp, {"ok": True, "pinned": "steam:1"})
        req = json.loads(out["raw"].decode("utf-8").strip())
        self.assertEqual(req["cmd"], "pin_android")
        self.assertEqual(req["name"], "Hades")
        self.assertEqual(req["kind"], "game")
        self.assertEqual(req["steam_appid"], 1145360)
        self.assertEqual(req["desktop_id"], "")
        self.assertEqual(base64.b64decode(req["icon_png_b64"]), PNG_1x1)

    def test_app_request_without_icon(self) -> None:
        with tempfile.TemporaryDirectory(dir="/tmp") as d:
            sock = str(Path(d) / "pin.sock")
            out: dict = {}
            t = _serve_once(sock, b'{"ok": true}\n', out)
            send_pin_request("Calculator", "app", desktop_id="org.gnome.Calculator", socket_path=sock)
            t.join(5)
        req = json.loads(out["raw"].decode("utf-8").strip())
        self.assertEqual(req["kind"], "app")
        self.assertEqual(req["desktop_id"], "org.gnome.Calculator")
        self.assertEqual(req["icon_png_b64"], "")
        self.assertEqual(req["steam_appid"], 0)

    def test_host_rejection_raises(self) -> None:
        with tempfile.TemporaryDirectory(dir="/tmp") as d:
            sock = str(Path(d) / "pin.sock")
            t = _serve_once(sock, b'{"ok": false, "error": "no shortcut support"}\n', {})
            with self.assertRaises(BridgeError):
                send_pin_request("X", "app", desktop_id="x", socket_path=sock)
            t.join(5)

    def test_bad_kind_and_empty_name_rejected(self) -> None:
        with self.assertRaises(BridgeError):
            send_pin_request("X", "widget", socket_path="/nonexistent")
        with self.assertRaises(BridgeError):
            send_pin_request("  ", "app", socket_path="/nonexistent")


class DesktopLookupTests(unittest.TestCase):
    def test_find_and_read_desktop_entry(self) -> None:
        with tempfile.TemporaryDirectory() as d:
            share = Path(d)
            apps = share / "applications"
            apps.mkdir()
            entry = apps / "lodos-test-pin-only.desktop"
            entry.write_text(
                "[Desktop Entry]\nType=Application\nName=Pin Test\nName[tr]=Pin Testi\n"
                "Icon=lodos-test-icon\nExec=true\n\n[Desktop Action new]\nName=New\n",
                encoding="utf-8",
            )
            self.assertEqual(find_desktop_file("lodos-test-pin-only", [share]), entry)
            self.assertEqual(find_desktop_file("lodos-test-pin-only.desktop", [share]), entry)
            self.assertIsNone(find_desktop_file("lodos-test-missing", [share]))
            for lang, name in (("C", "Pin Test"), ("de_DE.UTF-8", "Pin Test"), ("tr_TR.UTF-8", "Pin Testi")):
                with mock.patch.dict(os.environ, {"LC_ALL": lang}):
                    self.assertEqual(read_desktop_entry(entry), (name, "lodos-test-icon"))

    def test_resolve_icon_prefers_small_hicolor_png(self) -> None:
        with tempfile.TemporaryDirectory() as d:
            share = Path(d)
            apps = share / "icons" / "hicolor" / "48x48" / "apps"
            apps.mkdir(parents=True)
            (apps / "lodos-test-icon.png").write_bytes(PNG_1x1)
            self.assertEqual(resolve_icon_png("lodos-test-icon", shares=[share]), PNG_1x1)
            self.assertIsNone(resolve_icon_png("lodos-test-nothing", shares=[share]))
            self.assertIsNone(resolve_icon_png("../etc/passwd", shares=[share]))


class PinCliTests(unittest.TestCase):
    CLI = GC_DIR / "lodos-pin-android"

    def _run(self, *args: str) -> subprocess.CompletedProcess:
        return subprocess.run(
            [sys.executable, str(self.CLI), *args], capture_output=True, text=True, timeout=30, check=False,
        )

    def test_unknown_desktop_id_fails(self) -> None:
        r = self._run("--socket", "/nonexistent", "lodos-test-no-such-app")
        self.assertEqual(r.returncode, 1)
        self.assertTrue(r.stdout.startswith("PIN_FAIL "), r.stdout)

    def test_game_without_socket_fails(self) -> None:
        r = self._run("--socket", "/nonexistent", "--steam-appid", "1145360", "--name", "Hades")
        self.assertEqual(r.returncode, 1)
        self.assertTrue(r.stdout.startswith("PIN_FAIL "), r.stdout)


if __name__ == "__main__":
    unittest.main()
