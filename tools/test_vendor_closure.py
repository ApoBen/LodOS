#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Unit tests for tools/vendor-closure.py against temp fixture trees.

The tool COPIES files into android/winlator, so tests never import or exec it
against the real tree: each test builds a fixture repo (build/research +
android/winlator) in a temp dir and runs the tool there via subprocess.
"""

from __future__ import annotations

import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TOOL = ROOT / "tools" / "vendor-closure.py"


def write(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)


class VendorClosureTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = Path(tempfile.mkdtemp(prefix="vc-test-"))
        # Fixture layout mirrors ROOT: tools/, build/research/, android/winlator/
        self.tmp.joinpath("tools").mkdir()
        shutil.copyfile(TOOL, self.tmp / "tools" / "vendor-closure.py")
        self.up = self.tmp / "build/research/gamenative-src/app/src/main/java/app/gamenative"
        self.dest = self.tmp / "android/winlator/src/main/java"
        (self.dest / "com/winlator").mkdir(parents=True)

    def tearDown(self) -> None:
        shutil.rmtree(self.tmp, ignore_errors=True)

    def run_tool(self) -> subprocess.CompletedProcess:
        return subprocess.run(
            [sys.executable, "-I", str(self.tmp / "tools" / "vendor-closure.py")],
            capture_output=True, text=True, check=True, cwd=self.tmp)

    def copied(self) -> set[str]:
        return {p.relative_to(self.dest).as_posix()
                for p in self.dest.rglob("*") if p.is_file()}

    def test_closure_follows_imports_and_cuts_prefixes(self) -> None:
        write(self.up / "Plain.kt", "package app.gamenative\nclass Plain\n")
        write(self.up / "utils/Helper.kt",
              "package app.gamenative.utils\nimport app.gamenative.Plain\n"
              "class Helper { val p = Plain() }\n")
        write(self.up / "utils/SteamUtils.kt", "package app.gamenative.utils\nclass SteamUtils\n")
        write(self.up / "service/download/Downloader.kt",
              "package app.gamenative.service.download\nclass Downloader\n")
        write(self.up / "api/Backend.kt", "package app.gamenative.api\nclass Backend\n")
        write(self.dest / "com/winlator/Main.java",
              "package com.winlator;\nimport app.gamenative.utils.Helper;\n"
              "import app.gamenative.utils.SteamUtils;\n"
              "import app.gamenative.service.download.Downloader;\n"
              "import app.gamenative.api.Backend;\npublic class Main { }\n")
        out = self.run_tool().stdout
        self.assertIn("CLOSURE_FILES=2", out)  # Helper + transitively imported Plain
        copied = self.copied()
        self.assertIn("app/gamenative/Plain.kt", copied)
        self.assertIn("app/gamenative/utils/Helper.kt", copied)
        self.assertNotIn("app/gamenative/utils/SteamUtils.kt", copied)
        self.assertNotIn("app/gamenative/service/download/Downloader.kt", copied)
        self.assertNotIn("app/gamenative/api/Backend.kt", copied)

    def test_dragonbra_import_and_stub_roots_excluded(self) -> None:
        write(self.up / "Native.kt",
              "package app.gamenative\nimport `in`.dragonbra.jinxsomething.Foo\nclass Native\n")
        write(self.up / "MainActivity.kt", "package app.gamenative\nclass MainActivity\n")
        write(self.dest / "com/winlator/Main.java",
              "package com.winlator;\nimport app.gamenative.Native;\n"
              "import app.gamenative.MainActivity;\npublic class Main { }\n")
        out = self.run_tool().stdout
        self.assertIn("CLOSURE_FILES=0", out)
        self.assertIn("ROOT app.gamenative.MainActivity", out)  # listed, but stubbed
        copied = self.copied()
        self.assertNotIn("app/gamenative/Native.kt", copied)
        self.assertNotIn("app/gamenative/MainActivity.kt", copied)

    def test_stale_dest_files_cleaned_and_host_files_kept(self) -> None:
        write(self.dest / "app/gamenative/Stale.kt", "package app.gamenative\nclass Stale\n")
        write(self.dest / "app/gamenative/BuildConfig.kt", "package app.gamenative\n// host\n")
        write(self.up / "Plain.kt", "package app.gamenative\nclass Plain\n")
        write(self.dest / "com/winlator/Main.java",
              "package com.winlator;\nimport app.gamenative.Plain;\npublic class Main { }\n")
        self.run_tool()
        remaining = self.copied()
        self.assertNotIn("app/gamenative/Stale.kt", remaining)
        self.assertIn("app/gamenative/BuildConfig.kt", remaining)  # HOST_FILES kept
        self.assertIn("app/gamenative/Plain.kt", remaining)


if __name__ == "__main__":
    unittest.main(verbosity=2)