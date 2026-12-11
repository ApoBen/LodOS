# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Tests for Game Center desktop entry generation (T478)."""

from __future__ import annotations

import sys
import tempfile
import unittest
from pathlib import Path

GC_DIR = Path(__file__).resolve().parent
if str(GC_DIR) not in sys.path:
    sys.path.insert(0, str(GC_DIR))

from lodos_gamecenter.desktop_entry import desktop_entry_text, write_game_desktop_entry  # noqa: E402
from lodos_gamecenter.store import GameRecord  # noqa: E402


class DesktopEntryTests(unittest.TestCase):
    def test_steam_game_uses_appid_and_icon(self) -> None:
        g = GameRecord(id="hades", name="Hades", exe="", steam_appid=1145360)
        text = desktop_entry_text(g, icon="/home/x/.cache/lodos/icons/1145360.png")
        self.assertIn("Exec=lodos-launch-game --steam-appid 1145360 --name Hades\n", text)
        self.assertIn("Icon=/home/x/.cache/lodos/icons/1145360.png\n", text)
        self.assertTrue(text.startswith("[Desktop Entry]\nType=Application\nName=Hades\n"))

    def test_exe_game_quotes_special_chars(self) -> None:
        g = GameRecord(id="g1", name='A "B" $x', exe="/sdcard/Games/a b.exe")
        text = desktop_entry_text(g)
        # spec: inside quotes \\ " ` $ are escaped; the whole value is also string-escaped (\\\\)
        self.assertIn('Exec=lodos-launch-game --exe "/sdcard/Games/a b.exe" --name "A \\\\"B\\\\" \\\\$x"\n', text)
        self.assertNotIn("Icon=", text)

    def test_write_file_and_reject_unsafe_id(self) -> None:
        with tempfile.TemporaryDirectory() as d:
            p = write_game_desktop_entry(GameRecord(id="hades", name="Hades", exe="", steam_appid=1), Path(d))
            self.assertEqual(p.name, "lodos-game-hades.desktop")
            self.assertIn("Exec=lodos-launch-game --steam-appid 1", p.read_text(encoding="utf-8"))
            with self.assertRaises(ValueError):
                write_game_desktop_entry(GameRecord(id="../evil", name="x", exe=""), Path(d))


if __name__ == "__main__":
    unittest.main()
