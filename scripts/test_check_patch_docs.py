#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Unit tests for scripts/check-patch-docs.py (stdlib unittest, tempfile only)."""

from __future__ import annotations

import importlib.util
import io
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCRIPT = ROOT / "scripts" / "check-patch-docs.py"
GC_DIR = ROOT / "guest" / "gamecenter"
if str(GC_DIR) not in sys.path:
    sys.path.insert(0, str(GC_DIR))


def load_module():
    spec = importlib.util.spec_from_file_location("check_patch_docs", SCRIPT)
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


CPD = load_module()


def make_readme(patch_names: tuple[str, ...] = (), words: tuple[str, ...] = CPD.REQUIRED_WORDS) -> str:
    lines = list(words)
    lines.extend(patch_names)
    return "\n".join(lines) + "\n"


class CheckPatchDocsTests(unittest.TestCase):
    def test_ok_project(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            proj = root / "patches" / "proj"
            proj.mkdir(parents=True)
            (proj / "README.md").write_text(make_readme(("0001-fix.patch",)), encoding="utf-8")
            (proj / "0001-fix.patch").write_text("dummy", encoding="utf-8")
            buf = io.StringIO()
            with redirect_stdout(buf):
                rc = CPD.check_repo(root)
            self.assertEqual(rc, 0)
            self.assertIn("OK 1 projects 1 patches", buf.getvalue())

    def test_missing_readme_and_missing_words(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            proj = root / "patches" / "proj"
            proj.mkdir(parents=True)
            (proj / "0001-a.patch").write_text("dummy", encoding="utf-8")
            buf = io.StringIO()
            with redirect_stdout(buf):
                rc = CPD.check_repo(root)
            self.assertEqual(rc, 1)
            out = buf.getvalue()
            self.assertIn("missing README.md", out)
            self.assertNotIn("missing required word", out)

    def test_patch_not_mentioned_and_missing_word(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            proj = root / "patches" / "proj"
            proj.mkdir(parents=True)
            (proj / "README.md").write_text(make_readme(words=("what", "why", "test")), encoding="utf-8")
            (proj / "0002-b.patch").write_text("dummy", encoding="utf-8")
            buf = io.StringIO()
            with redirect_stdout(buf):
                rc = CPD.check_repo(root)
            self.assertEqual(rc, 1)
            out = buf.getvalue()
            self.assertIn("0002-b.patch: not mentioned in README.md", out)
            self.assertIn("missing required word 'upstreamable'", out)

    def test_no_patches_dir(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            buf = io.StringIO()
            with redirect_stdout(buf):
                rc = CPD.check_repo(Path(td))
            self.assertEqual(rc, 1)
            self.assertIn("patches: directory not found", buf.getvalue())


if __name__ == "__main__":
    unittest.main()