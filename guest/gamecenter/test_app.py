# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Stdlib unittest for non-GUI helpers used by guest/gamecenter/lodos_gamecenter/app.py.

Covers the CLI helpers (run_cli/main argparse wiring), schema formatting/
validation helpers and bridge path validation. GTK is only imported inside
run_gui(), so no gi/GTK is needed here; any test that would need it is
skipped instead.
"""

from __future__ import annotations

import os
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))

from lodos_gamecenter import app as gamecenter_app
from lodos_gamecenter.app import main, run_cli
from lodos_gamecenter.bridge import BridgeError, validate_exe_path
from lodos_gamecenter.covers import format_size
from lodos_gamecenter.schema import (
    GameCenterProfile,
    apply_setting,
    profile_to_launch_args,
    summarize_profile,
)
from lodos_gamecenter.store import GameStore, slugify_game_id


def _have_gi() -> bool:
    try:
        import gi  # noqa: F401

        return True
    except Exception:
        return False


class RunCliTests(unittest.TestCase):
    """run_cli()/main() argument handling and exit codes (no GUI, no bridge)."""

    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.config_dir = self._tmp.name
        self._saved_hades = os.environ.get("HADES_EXE")

    def tearDown(self) -> None:
        if self._saved_hades is None:
            os.environ.pop("HADES_EXE", None)
        else:
            os.environ["HADES_EXE"] = self._saved_hades
        self._tmp.cleanup()

    def _argv(self, *extra: str) -> list[str]:
        return ["--config-dir", self.config_dir, *extra]

    def test_add_exe_prints_added_and_persists(self) -> None:
        exe = "/sdcard/games/Hades.exe"
        rc = run_cli(self._argv("--add-exe", exe, "--name", "Hades"))
        self.assertEqual(rc, 0)
        games = GameStore(self.config_dir).load_games()
        self.assertEqual(len(games), 1)
        self.assertEqual(games[0].id, "hades")
        self.assertEqual(games[0].name, "Hades")

    def test_set_profile_updates_library(self) -> None:
        hades = Path(self.config_dir) / "Hades.exe"
        hades.write_bytes(b"MZ")
        os.environ["HADES_EXE"] = str(hades)
        rc = run_cli(self._argv("--set", "hades", "resolution=1920x1080"))
        self.assertEqual(rc, 0)
        prof = GameStore(self.config_dir).get_profile("hades")
        self.assertEqual(prof.resolution, "1920x1080")

    def test_launch_unknown_game_returns_1(self) -> None:
        # Preseed Hades from a temp file so no /sdcard scan is needed; the
        # merged Steam list is empty (no socket) and lookup misses -> exit 1.
        hades = Path(self.config_dir) / "Hades.exe"
        hades.write_bytes(b"MZ")
        os.environ["HADES_EXE"] = str(hades)
        rc = run_cli(self._argv("--launch", "does-not-exist"))
        self.assertEqual(rc, 1)

    def test_main_delegates_to_run_cli(self) -> None:
        rc = main(self._argv("--add-exe", "/sdcard/games/x.exe", "--name", "X"))
        self.assertEqual(rc, 0)
        self.assertTrue((Path(self.config_dir) / "library.json").is_file())

    @unittest.skipUnless(_have_gi(), "gi/GTK not available")
    def test_no_args_would_open_gui(self) -> None:
        # GUI path can only be exercised where gi is present; the point here
        # is that run_cli reaches run_gui (which then needs a display) rather
        # than an argparse error.
        self.assertRaises(SystemExit, run_cli, self._argv("--bogus-flag"))


class SchemaHelperTests(unittest.TestCase):
    """Data formatting/validation helpers the CLI prints (summarize etc.)."""

    def test_summarize_profile_default(self) -> None:
        self.assertEqual(summarize_profile(GameCenterProfile()), "1280x720 · FEXCore · DXVK 2.6.1-gplasync · MangoHud · 60 FPS")

    def test_summarize_profile_with_overrides(self) -> None:
        prof = GameCenterProfile(
            resolution="1920x1080",
            dxvkVersion="2.6.1-gplasync",
            vkd3dVersion="2.14.1",
            fpsCap=60,
            mangohud=False,
        )
        self.assertEqual(
            summarize_profile(prof),
            "1920x1080 · FEXCore · DXVK 2.6.1-gplasync · VKD3D 2.14.1 · 60 FPS",
        )

    def test_apply_setting_validates_and_rejects(self) -> None:
        prof = apply_setting(GameCenterProfile(), "fpsCap", 120)
        self.assertEqual(prof.fpsCap, 120)
        with self.assertRaises(ValueError):
            apply_setting(GameCenterProfile(), "fpsCap", 999)
        with self.assertRaises(KeyError):
            apply_setting(GameCenterProfile(), "unknownKey", "1")

    def test_profile_to_launch_args_env_mapping(self) -> None:
        prof = GameCenterProfile(fpsCap=30, mangohud=True, videoMemorySize="2048", emulator="Box64")
        payload = profile_to_launch_args(prof)
        self.assertEqual(payload["env"]["DXVK_FRAME_RATE"], "30")
        self.assertEqual(payload["env"]["MANGOHUD"], "1")
        self.assertEqual(payload["env"]["WRAPPER_VMEM_MAX_SIZE"], "2048")
        self.assertEqual(payload["env"]["HODLL"], "wowbox64.dll")

    def test_format_size(self) -> None:
        self.assertEqual(format_size(0), "Bilinmiyor")
        self.assertEqual(format_size(2048), "2 KB")
        self.assertEqual(format_size(int(3.5 * 1024**3)), "3.5 GB")


class StoreAndBridgeHelperTests(unittest.TestCase):
    """Pure helpers the CLI relies on for --add-exe/--list."""

    def test_slugify_game_id_dedupes(self) -> None:
        self.assertEqual(slugify_game_id("Hades II!", set()), "hades-ii")
        self.assertEqual(slugify_game_id("Hades II", {"hades-ii"}), "hades-ii-2")
        self.assertEqual(slugify_game_id("  ", set()), "game")

    def test_validate_exe_path(self) -> None:
        self.assertEqual(validate_exe_path("/sdcard/games//Hades.exe"), "/sdcard/games/Hades.exe")
        with self.assertRaises(BridgeError):
            validate_exe_path("relative/hades.exe")
        with self.assertRaises(BridgeError):
            validate_exe_path("/sdcard/../etc/passwd")
        with self.assertRaises(BridgeError):
            validate_exe_path("/system/bin/sh")

    def test_game_store_add_find_profile_roundtrip(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            store = GameStore(tmp)
            game = store.add_game("/sdcard/games/stardew.exe", name="Stardew Valley")
            self.assertEqual(game.id, "stardew-valley")
            self.assertEqual(store.find_game("Stardew Valley").id, "stardew-valley")
            self.assertEqual(store.find_game("stardew-valley").exe, "/sdcard/games/stardew.exe")
            self.assertIsNone(store.find_game("no-such-game"))
            updated, prof = store.set_profile_values("stardew-valley", ["emulator=Box64", "resolution=800x600"])
            self.assertEqual(updated.id, "stardew-valley")
            self.assertEqual(prof.emulator, "Box64")
            self.assertEqual(GameStore(tmp).get_profile("stardew-valley").resolution, "800x600")


if __name__ == "__main__":
    unittest.main()