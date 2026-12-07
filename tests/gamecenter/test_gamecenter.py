# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
import json
import os
from pathlib import Path
import socket
import sys
import tempfile
import threading
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "guest" / "gamecenter"))

from lodos_gamecenter.app import run_cli  # noqa: E402
from lodos_gamecenter.bridge import (  # noqa: E402
    BridgeError,
    build_bridge_request,
    launch_game,
    merged_games,
    steam_app_info,
    steam_login,
    steam_progress,
    steam_records,
    validate_exe_path,
)
from lodos_gamecenter.covers import (  # noqa: E402
    CoverCache,
    capsule_candidate_urls,
    filter_and_sort_games,
    format_size,
    hero_candidate_urls,
)
from lodos_gamecenter.schema import GameCenterProfile, apply_setting, profile_to_launch_args  # noqa: E402
from lodos_gamecenter.store import GameRecord, GameStore  # noqa: E402


class GameCenterTests(unittest.TestCase):
    def test_profile_load_save_roundtrip(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            store = GameStore(td)
            game = store.add_game("/sdcard/Games/Hades/Hades.exe", name="Hades")
            self.assertEqual(game.id, "hades")
            prof = GameCenterProfile(
                resolution="1920x1080",
                mangohud=False,
                fpsCap=60,
                dxvkVersion="2.6.1-gplasync",
                vkd3dVersion="2.14.1",
                videoMemorySize="4096",
                gpuName="NVIDIA GeForce RTX 3070",
                emulator="Box64",
                box64Preset="COMPATIBILITY",
                cpuList="4,5,6,7",
                showControls=False,
                controlsProfileId=3,
            )
            store.save_profile(game.id, prof)
            reloaded = GameStore(td).get_profile(game.id)
            self.assertEqual(reloaded, prof)

    def test_settings_to_launch_args_mapping(self) -> None:
        p = GameCenterProfile(
            resolution="1280x720",
            mangohud=True,
            fpsCap=60,
            videoMemorySize="2048",
            emulator="FEXCore",
        )
        mapped = profile_to_launch_args(p)
        self.assertEqual(mapped["profile"]["resolution"], "1280x720")
        self.assertEqual(mapped["env"]["DXVK_FRAME_RATE"], "60")
        self.assertEqual(mapped["env"]["MANGOHUD_CONFIG"], "fps_limit=60")
        self.assertEqual(mapped["env"]["MANGOHUD"], "1")
        self.assertEqual(mapped["env"]["WRAPPER_VMEM_MAX_SIZE"], "2048")
        self.assertEqual(mapped["env"]["HODLL"], "libwow64fex.dll")

        p_box = apply_setting(p, "emulator", "Box64")
        self.assertEqual(profile_to_launch_args(p_box)["env"]["HODLL"], "wowbox64.dll")

    def test_rejects_unsupported_settings(self) -> None:
        p = GameCenterProfile()
        with self.assertRaises(ValueError):
            apply_setting(p, "resolution", "9999x9999")
        with self.assertRaises(ValueError):
            apply_setting(p, "graphicsDriver", "Turnip")
        with self.assertRaises(ValueError):
            apply_setting(p, "vkd3dVersion", "3.0b")
        with self.assertRaises(KeyError):
            apply_setting(p, "nonexistent", "1")

    def test_trust_boundary_exe_validation(self) -> None:
        self.assertEqual(validate_exe_path("/sdcard/Games/Hades.exe"), "/sdcard/Games/Hades.exe")
        self.assertEqual(
            validate_exe_path("/data/user/0/org.lodos.app/files/gn/test.exe"),
            "/data/user/0/org.lodos.app/files/gn/test.exe",
        )
        self.assertEqual(
            validate_exe_path("/data/user/0/org.lodos.app/Steam/steamapps/common/Blasphemous/Blasphemous.exe"),
            "/data/user/0/org.lodos.app/Steam/steamapps/common/Blasphemous/Blasphemous.exe",
        )
        for bad in [
            "",
            "relative/Hades.exe",
            "/etc/passwd",
            "/sdcard/../etc/passwd",
            "/sdcard/Games/x.exe\0bad",
            "/tmp/evil.exe",
        ]:
            with self.assertRaises(BridgeError, msg=f"expected reject for {bad!r}"):
                validate_exe_path(bad)

    def test_preseed_hades_from_env(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            fake_exe = Path(td) / "Hades.exe"
            fake_exe.write_bytes(b"MZ")
            store = GameStore(Path(td) / "cfg")
            old = os.environ.get("HADES_EXE")
            try:
                os.environ["HADES_EXE"] = str(fake_exe)
                seeded = store.ensure_preseeded_hades(sdcard_roots=())
                self.assertIsNotNone(seeded)
                self.assertEqual(seeded.name, "Hades")
                self.assertEqual(seeded.exe, str(fake_exe))
            finally:
                if old is None:
                    os.environ.pop("HADES_EXE", None)
                else:
                    os.environ["HADES_EXE"] = old

    def test_cli_set_and_launch_uses_bridge(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            cfg = Path(td) / "cfg"
            sock_path = Path(td) / "game-launch.sock"
            received: list[dict] = []

            srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            srv.bind(str(sock_path))
            srv.listen(1)

            def _serve() -> None:
                conn, _ = srv.accept()
                with conn:
                    data = b""
                    while not data.endswith(b"\n"):
                        chunk = conn.recv(4096)
                        if not chunk:
                            break
                        data += chunk
                    received.append(json.loads(data.decode("utf-8")))
                    conn.sendall(b'{"ok":true}\n')

            t = threading.Thread(target=_serve, daemon=True)
            t.start()
            try:
                store = GameStore(cfg)
                store.add_game("/sdcard/Games/Hades/x64Vk/Hades.exe", name="Hades")
                rc = run_cli([
                    "--config-dir", str(cfg),
                    "--socket", str(sock_path),
                    "--set", "Hades", "resolution=1280x720", "mangohud=true",
                    "--launch", "Hades",
                ])
                self.assertEqual(rc, 0)
                t.join(timeout=2.0)
                self.assertEqual(len(received), 1)
                self.assertEqual(received[0]["source"], "lodos-gamecenter")
                self.assertEqual(received[0]["exe"], "/sdcard/Games/Hades/x64Vk/Hades.exe")
                self.assertEqual(received[0]["profile"]["resolution"], "1280x720")
            finally:
                srv.close()

    def test_build_bridge_request_rejects_bad_exe(self) -> None:
        with self.assertRaises(BridgeError):
            build_bridge_request("/usr/bin/id", {})
        with self.assertRaises(BridgeError):
            launch_game(
                GameStore("/tmp").add_game if False else type("G", (), {"exe": "/etc/shadow", "name": "x", "args": []})(),
                GameCenterProfile(),
                socket_path="/nonexistent",
            )

    def test_send_launch_request_wraps_connection_refused(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            sock_path = Path(td) / "stale.sock"
            srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            srv.bind(str(sock_path))
            srv.close()
            with self.assertRaises(BridgeError):
                launch_game(
                    type("G", (), {"exe": "/sdcard/Games/Hades.exe", "name": "Hades", "args": []})(),
                    GameCenterProfile(),
                    socket_path=sock_path,
                )

    def _fake_steam_server(self, td: str, replies: dict, seen: list):
        sock_path = Path(td) / "s.sock"
        srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        srv.bind(str(sock_path))
        srv.listen(4)

        def _serve() -> None:
            while True:
                try:
                    conn, _ = srv.accept()
                except OSError:
                    return
                with conn:
                    data = b""
                    while not data.endswith(b"\n"):
                        c = conn.recv(4096)
                        if not c:
                            break
                        data += c
                    req = json.loads(data.decode())
                    seen.append(req)
                    conn.sendall((json.dumps(replies.get(req.get("cmd"), {"ok": True})) + "\n").encode())

        threading.Thread(target=_serve, daemon=True).start()
        return srv, sock_path

    def test_merged_games_and_steam_launch(self) -> None:
        exe = "/data/user/0/org.lodos.app/files/steam/220/g.exe"
        replies = {
            "list-steam": {"ok": True, "games": [{"appid": 220, "name": "HL2", "exe": exe}, {"bad": 1}]},
            "steam-progress": {"ok": True, "progress": 0.5, "done": False},
        }
        seen: list[dict] = []
        with tempfile.TemporaryDirectory() as td:
            srv, sp = self._fake_steam_server(td, replies, seen)
            try:
                store = GameStore(Path(td) / "cfg")
                store.add_game("/sdcard/Games/a.exe", name="A")
                games = merged_games(store, sp)
                self.assertEqual([g.id for g in games], ["a", "steam:220"])
                self.assertEqual(steam_progress(220, sp)["progress"], 0.5)
                launch_game(games[1], GameCenterProfile(), socket_path=sp)
                self.assertEqual(seen[-1]["steam_appid"], 220)
                self.assertEqual(seen[-1]["exe"], exe)
                launch_game(games[0], GameCenterProfile(), socket_path=sp)
                self.assertNotIn("steam_appid", seen[-1])
            finally:
                srv.close()
            # unreachable socket: only library games
            self.assertEqual([g.id for g in merged_games(store, Path(td) / "none.sock")], ["a"])
            # steam records never persisted into library.json
            self.assertNotIn("steam", (Path(td) / "cfg" / "library.json").read_text())

    def test_filter_and_sort_games(self) -> None:
        games = [
            GameRecord(id="steam:10", name="Zelda", exe="", steam_appid=10, installed=False, last_played=0),
            GameRecord(id="steam:20", name="Apex", exe="/d/a.exe", steam_appid=20, installed=True, last_played=100),
            GameRecord(id="hades", name="Hades", exe="/sdcard/Hades.exe", installed=True, last_played=500),
        ]
        self.assertEqual([g.id for g in filter_and_sort_games(games, sort_by="az")], ["steam:20", "hades", "steam:10"])
        self.assertEqual([g.id for g in filter_and_sort_games(games, sort_by="recent")], ["hades", "steam:20", "steam:10"])
        self.assertEqual([g.id for g in filter_and_sort_games(games, filt="installed", sort_by="az")], ["steam:20", "hades"])
        self.assertEqual([g.id for g in filter_and_sort_games(games, filt="not_installed")], ["steam:10"])
        self.assertEqual([g.id for g in filter_and_sort_games(games, filt="installed", downloading_appids={10}, sort_by="az")], ["steam:20", "hades", "steam:10"])
        self.assertEqual([g.id for g in filter_and_sort_games(games, query="had")], ["hades"])
        app_src = (Path(__file__).resolve().parents[2] / "guest" / "gamecenter" / "lodos_gamecenter" / "app.py").read_text(encoding="utf-8")
        for lbl in ("Kütüphane", "İndirmeler", "Ekle"):
            self.assertIn(lbl, app_src)

    def test_cover_cache_local_http_and_fallbacks(self) -> None:
        from http.server import BaseHTTPRequestHandler, HTTPServer

        png = b"\x89PNG\r\n\x1a\n" + b"\x00" * 32

        class H(BaseHTTPRequestHandler):
            def do_GET(self):
                if self.path == "/404":
                    self.send_response(404)
                    self.end_headers()
                elif self.path == "/bad":
                    self.send_response(200)
                    self.end_headers()
                    self.wfile.write(b"<html>not an image</html>")
                else:
                    self.send_response(200)
                    self.end_headers()
                    self.wfile.write(png)

            def log_message(self, *args):
                pass

        srv = HTTPServer(("127.0.0.1", 0), H)
        port = srv.server_address[1]
        threading.Thread(target=srv.serve_forever, daemon=True).start()
        try:
            with tempfile.TemporaryDirectory() as td:
                cache = CoverCache(td, max_workers=1)
                done = threading.Event()
                got: list[Path | None] = []
                cache.fetch_async(
                    "capsule_220",
                    [f"http://127.0.0.1:{port}/404", f"http://127.0.0.1:{port}/bad", f"http://127.0.0.1:{port}/ok.png"],
                    lambda p: (got.append(p), done.set()),
                )
                self.assertTrue(done.wait(timeout=5.0))
                self.assertIsNotNone(got[0])
                self.assertTrue(got[0].is_file())
                self.assertEqual(cache.cached_path("capsule_220"), got[0])
        finally:
            srv.shutdown()
            srv.server_close()

        g = GameRecord(id="steam:220", name="HL2", exe="", steam_appid=220, capsule_url="https://x/c.jpg", header_url="https://x/h.jpg")
        self.assertEqual(capsule_candidate_urls(g)[0], "https://x/c.jpg")
        self.assertIn("https://x/h.jpg", hero_candidate_urls(g))
        self.assertEqual(format_size(1536), "1536 B" if False else "2 KB")

    def test_steam_login_and_app_info_bridge(self) -> None:
        replies = {
            "steam-login": {"ok": True},
            "steam-app-info": {"ok": True, "appid": 220, "installed": False, "install_size": 5368709120},
        }
        seen: list[dict] = []
        with tempfile.TemporaryDirectory() as td:
            srv, sp = self._fake_steam_server(td, replies, seen)
            try:
                self.assertTrue(steam_login(sp)["ok"])
                self.assertEqual(seen[-1]["cmd"], "steam-login")
                info = steam_app_info(220, sp)
                self.assertEqual(info["install_size"], 5368709120)
                recs = steam_records([{"appid": 220, "name": "HL2", "capsule_url": "https://c", "installed": False}], default_installed=False)
                self.assertFalse(recs[0].installed)
                self.assertEqual(recs[0].capsule_url, "https://c")
            finally:
                srv.close()


if __name__ == "__main__":
    unittest.main()
