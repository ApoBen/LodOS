#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Tests for lodos-launch-game profile/launch-args logic and store fake-tree Hades discovery (T491)."""

from __future__ import annotations

import importlib.util
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path

GC_DIR = Path(__file__).resolve().parent
if str(GC_DIR) not in sys.path:
    sys.path.insert(0, str(GC_DIR))

sys.modules.setdefault("lodos_gamecenter", importlib.import_module("lodos_gamecenter"))

from importlib.machinery import SourceFileLoader  # noqa: E402

# the CLI file has no .py suffix, so spec_from_file_location cannot guess a loader
_spec = importlib.util.spec_from_file_location(
    "launch_game_cli", GC_DIR / "lodos-launch-game", loader=SourceFileLoader("launch_game_cli", str(GC_DIR / "lodos-launch-game"))
)
assert _spec and _spec.loader
launch = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(launch)

from lodos_gamecenter.schema import GameCenterProfile, profile_to_launch_args  # noqa: E402
from lodos_gamecenter.store import GameRecord, GameStore, _find_hades_on_sdcard  # noqa: E402


class LoadProfileArgTests(unittest.TestCase):
    def test_empty_profile_gets_launch_args(self) -> None:
        self.assertEqual(launch._load_profile_arg(None), profile_to_launch_args(GameCenterProfile()))
        self.assertEqual(launch._load_profile_arg(""), profile_to_launch_args(GameCenterProfile()))

    def test_inline_json_profile_dict(self) -> None:
        mapped = launch._load_profile_arg(json.dumps({"resolution": "1920x1080"}))
        self.assertEqual(mapped["profile"]["resolution"], "1920x1080")
        self.assertIn("HODLL", mapped["env"])

    def test_profile_file_json(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            p = Path(tmp) / "prof.json"
            p.write_text(json.dumps({"profile": {"resolution": "1600x900"}}), encoding="utf-8")
            mapped = launch._load_profile_arg(str(p))
            self.assertEqual(mapped["profile"]["resolution"], "1600x900")

    def test_env_merged_into_mapped(self) -> None:
        data = {"profile": {"resolution": "800x600"}, "env": {"FOO": "bar"}}
        mapped = launch._load_profile_arg(json.dumps(data))
        self.assertEqual(mapped["env"]["FOO"], "bar")
        self.assertEqual(mapped["profile"]["resolution"], "800x600")

    def test_rejects_non_object(self) -> None:
        with self.assertRaises(ValueError):
            launch._load_profile_arg("[1,2]")

    def test_names_with_apostrophes_roundtrip(self) -> None:
        # DST-style apostrophe names must survive CLI JSON -> profile payload intact.
        name = "O'Brien's Quest: It's fine"
        req_payload = {"name": name, "profile": {"resolution": "1280x720"}}
        mapped = launch._load_profile_arg(json.dumps(req_payload))
        self.assertEqual(mapped["profile"]["resolution"], "1280x720")
        self.assertEqual(req_payload["name"], name)

    def test_rejects_bad_values(self) -> None:
        # unknown keys are ignored; bad known values raise
        mapped = launch._load_profile_arg(json.dumps({"nope": 1}))
        self.assertEqual(mapped["profile"], GameCenterProfile().to_dict())
        with self.assertRaises(ValueError):
            launch._load_profile_arg(json.dumps({"resolution": "nope"}))


class FakeTreeHadesTests(unittest.TestCase):
    def _make_tree(self, root: Path) -> None:
        (root / "games" / "Hades" / "x64Vk").mkdir(parents=True)
        (root / "games" / "Hades" / "x64Vk" / "Hades.exe").write_bytes(b"MZ")
        (root / "Android").mkdir()
        (root / "Android" / "data").mkdir()
        (root / "Android" / "data" / "Hades.exe").write_bytes(b"MZ")
        (root / "other.exe").write_bytes(b"MZ")  # stray exe, not in x64Vk

    def test_finds_hades_under_sdcard_root(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self._make_tree(root)
            self.assertEqual(_find_hades_on_sdcard([root]), str(root / "games" / "Hades" / "x64Vk" / "Hades.exe"))

    def test_missing_root_returns_none(self) -> None:
        self.assertIsNone(_find_hades_on_sdcard([Path("/nonexistent-lodos-t491")]))


class StoreFakeTreeTests(unittest.TestCase):
    def test_add_and_find_game(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            store = GameStore(Path(tmp))
            rec = store.add_game("/sdcard/games/bin/run.sh", name="Runner")
            self.assertEqual(rec.id, "runner")
            self.assertEqual(store.find_game("runner"), rec)
            # duplicate exe path returns the existing record, not a new one
            again = store.add_game("/sdcard/games/bin/run.sh", name="Runner 2")
            self.assertEqual(again.id, "runner")
            self.assertEqual(len(store.load_games()), 1)


if __name__ == "__main__":
    unittest.main()