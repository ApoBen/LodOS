#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Unit tests for tools/steam-closure.py."""

from __future__ import annotations

import importlib.util
import io
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TOOL = ROOT / "tools" / "steam-closure.py"


def load_module(path: Path = TOOL):
    spec = importlib.util.spec_from_file_location("steam_closure", path)
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    with redirect_stdout(io.StringIO()):  # module runs its BFS on import
        spec.loader.exec_module(mod)
    return mod


SC = load_module()


class SteamClosureTests(unittest.TestCase):
    def setUp(self) -> None:
        self._saved = (SC.files, SC.decl, SC.bypkg)
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self.tmp.name)
        SC.files, SC.decl, SC.bypkg = {}, {}, {}

    def tearDown(self) -> None:
        SC.files, SC.decl, SC.bypkg = self._saved
        self.tmp.cleanup()

    def add(self, rel: str, text: str) -> None:
        p = self.dir / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(text)
        SC.files[rel] = p
        pkg = SC.pkg_of(rel)
        SC.decl[(pkg, p.stem)] = rel
        SC.bypkg.setdefault(pkg, {})[p.stem] = rel

    def test_pkg_of_and_cut(self) -> None:
        self.assertEqual(SC.pkg_of("app/gamenative/db/AppDao.kt"), "app.gamenative.db")
        self.assertTrue(SC.cut("app.gamenative.ui.Screen"))
        self.assertFalse(SC.cut("app.gamenative.ui.enums.Foo"))  # ALLOW beats shorter CUT
        self.assertFalse(SC.cut("app.gamenative.b.UseCase"))

    def test_deps_resolves_import_and_flags_cut(self) -> None:
        self.add("app/gamenative/b/UseCase.kt", "package app.gamenative.b\nclass UseCase\n")
        self.add(
            "app/gamenative/a/Consumer.kt",
            "package app.gamenative.a\n"
            "import app.gamenative.b.UseCase\n"
            "import app.gamenative.ui.Screen\n"
            "class Consumer\n",
        )
        out, cuts = SC.deps("app/gamenative/a/Consumer.kt")
        self.assertEqual(out, {"app/gamenative/b/UseCase.kt"})
        self.assertEqual(cuts, {"app.gamenative.ui.Screen"})

    def test_deps_same_package_identifier(self) -> None:
        self.add("app/gamenative/a/Helper.kt", "package app.gamenative.a\nclass Helper\n")
        self.add(
            "app/gamenative/a/Other.kt",
            "package app.gamenative.a\nval x = Helper()\n",
        )
        out, cuts = SC.deps("app/gamenative/a/Other.kt")
        self.assertIn("app/gamenative/a/Helper.kt", out)
        self.assertNotIn("app/gamenative/a/Other.kt", out)
        self.assertEqual(cuts, set())

    def test_cli_closure_on_temp_tree(self) -> None:
        java = "third_party/src/GameNative/app/src/main/java"
        (self.dir / "tools").mkdir()
        (self.dir / "tools" / "steam-closure.py").write_bytes(TOOL.read_bytes())
        svc = self.dir / java / "app/gamenative/service/SteamService.kt"
        svc.parent.mkdir(parents=True)
        svc.write_text(
            "package app.gamenative.service\n"
            "import app.gamenative.b.Util\n"
            "import app.gamenative.ui.Thing\n"
            "class SteamService\n"
        )
        for rel, body in (
            ("app/gamenative/b/Util.kt", "package app.gamenative.b\nclass Util\n"),
            ("app/gamenative/ui/Thing.kt", "package app.gamenative.ui\nclass Thing\n"),
        ):
            p = self.dir / java / rel
            p.parent.mkdir(parents=True)
            p.write_text(body)
        proc = subprocess.run(
            [sys.executable, "-I", str(self.dir / "tools" / "steam-closure.py")],
            capture_output=True,
            text=True,
            check=True,
        )
        self.assertIn("files=2 ", proc.stdout)
        self.assertIn("app/gamenative/b/Util.kt", proc.stdout)
        self.assertNotIn("app/gamenative/ui/Thing.kt", proc.stdout.split("CUT symbols")[0])
        self.assertIn("app.gamenative.ui.Thing", proc.stdout.split("CUT symbols")[1])


if __name__ == "__main__":
    unittest.main(verbosity=2)
