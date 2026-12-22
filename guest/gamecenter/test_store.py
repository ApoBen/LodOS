#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Unit tests for guest/gamecenter/lodos_gamecenter/store.py."""

from __future__ import annotations

import importlib.util
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

GAMECENTER_DIR = Path(__file__).resolve().parent
STORE_PATH = GAMECENTER_DIR / "lodos_gamecenter" / "store.py"


def load_module():
    if str(GAMECENTER_DIR) not in sys.path:
        sys.path.insert(0, str(GAMECENTER_DIR))
    import lodos_gamecenter  # noqa: F401  # needed for relative `.schema` import

    spec = importlib.util.spec_from_file_location("lodos_gamecenter.store", STORE_PATH)
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    sys.modules["lodos_gamecenter.store"] = mod
    spec.loader.exec_module(mod)
    return mod


STORE = load_module()


class GameStoreTests(unittest.TestCase):
    def test_slugify_and_add_find_remove_game(self) -> None:
        self.assertEqual(STORE.slugify_game_id("Hades II!", set()), "hades-ii")
        self.assertEqual(STORE.slugify_game_id("...", set()), "game")
        self.assertEqual(STORE.slugify_game_id("Hades", {"hades", "hades-2"}), "hades-3")

        with tempfile.TemporaryDirectory() as tmp:
            store = STORE.GameStore(tmp)
            self.assertEqual(store.load_games(), [])

            g1 = store.add_game("/games/Hades/../Hades/Hades.exe", args=["-fullscreen"])
            self.assertEqual(g1.id, "hades")
            self.assertEqual(g1.name, "Hades")
            self.assertEqual(g1.exe, "/games/Hades/Hades.exe")
            self.assertEqual(g1.args, ["-fullscreen"])

            # Deduplicates by normalized exe path
            g1_dup = store.add_game("/games/Hades/Hades.exe", name="Other Name")
            self.assertEqual(g1_dup.id, g1.id)
            self.assertEqual(len(store.load_games()), 1)

            g2 = store.add_game("/games/Celeste/Celeste.exe", name="Hades")
            self.assertEqual(g2.id, "hades-2")

            self.assertEqual(store.find_game("hades").id, "hades")
            self.assertEqual(store.find_game("celeste.exe").id, "hades-2")
            self.assertEqual(store.find_game("/games/Hades/Hades.exe").id, "hades")
            self.assertIsNone(store.find_game("nonexistent"))

            store.set_profile_values("hades", ["fpsCap=60"])
            remaining = store.remove_game("hades")
            self.assertEqual([g.id for g in remaining], ["hades-2"])
            self.assertNotIn("hades", store.load_profiles())
            self.assertFalse((Path(tmp) / "library.json.tmp").exists())

    def test_profiles_and_malformed_json_handling(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            cfg = Path(tmp)
            store = STORE.GameStore(cfg)

            default_prof = store.get_profile("missing")
            self.assertEqual(default_prof.resolution, "1280x720")
            self.assertTrue(default_prof.mangohud)

            game = store.add_game("/games/HollowKnight/hollow_knight.exe", name="Hollow Knight")
            _, updated = store.set_profile_values(
                "Hollow Knight",
                ["resolution=1920x1080", "fpsCap=60", "mangohud=false"],
            )
            self.assertEqual(updated.resolution, "1920x1080")
            self.assertEqual(updated.fpsCap, 60)
            self.assertFalse(updated.mangohud)

            reloaded = store.get_profile(game.id)
            self.assertEqual(reloaded, updated)

            # The old default becomes "auto"; the same version chosen later stays
            store.profiles_path.write_text(json.dumps({game.id: {"dxvkVersion": "2.6.1-gplasync"}}), encoding="utf-8")
            self.assertEqual(store.get_profile(game.id).dxvkVersion, "auto")
            store.set_profile_values(game.id, ["dxvkVersion=2.6.1-gplasync"])
            self.assertEqual(store.get_profile(game.id).dxvkVersion, "2.6.1-gplasync")

            with self.assertRaises(KeyError):
                store.set_profile_values("unknown-game", ["fpsCap=30"])
            with self.assertRaises(ValueError):
                store.set_profile_values(game.id, ["bad_arg_no_equals"])

            # Non-list / non-dict JSON and invalid entries are safely ignored
            store.library_path.write_text(json.dumps({"not": "a list"}), encoding="utf-8")
            self.assertEqual(store.load_games(), [])
            store.library_path.write_text(
                json.dumps(["bad", {"id": "a", "name": "A", "exe": ""}, {"id": "b", "name": "B", "exe": "/b.exe"}]),
                encoding="utf-8",
            )
            self.assertEqual([g.id for g in store.load_games()], ["b"])

            store.profiles_path.write_text(json.dumps(["not", "a", "dict"]), encoding="utf-8")
            self.assertEqual(store.load_profiles(), {})

    def test_ensure_preseeded_hades_and_sdcard_discovery(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            sd = root / "sdcard"
            # Skipped directories should be ignored even if they contain Hades.exe
            skipped = sd / "Android" / "x64Vk"
            skipped.mkdir(parents=True)
            (skipped / "Hades.exe").write_bytes(b"skip")

            hidden = sd / ".hidden" / "x64Vk"
            hidden.mkdir(parents=True)
            (hidden / "Hades.exe").write_bytes(b"skip")

            self.assertIsNone(STORE._find_hades_on_sdcard([sd]))

            valid = sd / "Games" / "Hades" / "x64Vk"
            valid.mkdir(parents=True)
            hades_exe = valid / "Hades.exe"
            hades_exe.write_bytes(b"MZ")

            self.assertEqual(STORE._find_hades_on_sdcard([sd]), str(hades_exe))

            store = STORE.GameStore(root / "cfg1")
            with mock.patch.dict(os.environ, {"HADES_EXE": ""}):
                rec = store.ensure_preseeded_hades(sdcard_roots=[sd])
                self.assertIsNotNone(rec)
                assert rec is not None
                self.assertEqual(rec.name, "Hades")
                self.assertEqual(rec.exe, str(hades_exe))

            # Env var takes precedence when pointing to an existing regular file
            env_exe = root / "custom" / "Hades.exe"
            env_exe.parent.mkdir(parents=True)
            env_exe.write_bytes(b"MZ")
            store2 = STORE.GameStore(root / "cfg2")
            with mock.patch.dict(os.environ, {"HADES_EXE": str(env_exe)}):
                rec2 = store2.ensure_preseeded_hades(sdcard_roots=[sd])
                self.assertIsNotNone(rec2)
                assert rec2 is not None
                self.assertEqual(rec2.exe, str(env_exe))


if __name__ == "__main__":
    unittest.main(verbosity=2)
