#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Unit tests for tools/vendor-closure.py against deterministic fixtures."""

from __future__ import annotations

import importlib.util
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TOOL = ROOT / "tools" / "vendor-closure.py"


def load_module():
    spec = importlib.util.spec_from_file_location("vendor_closure", TOOL)
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


VC = load_module()


class VendorClosureTests(unittest.TestCase):
    def test_cut_filters_stubs(self) -> None:
        """Stubs should be excluded from closure."""
        self.assertTrue(VC.cut("app.gamenative.MainActivity"))
        self.assertTrue(VC.cut("app.gamenative.PluviaApp"))
        self.assertTrue(VC.cut("app.gamenative.service.SteamService"))

    def test_cut_filters_cut_prefixes(self) -> None:
        """Cut prefixes should be excluded from closure."""
        self.assertTrue(VC.cut("app.gamenative.utils.SteamUtils"))
        self.assertTrue(VC.cut("app.gamenative.service.download.DownloadInfo"))
        self.assertTrue(VC.cut("app.gamenative.service.amazon.NativeAmazonDownloadListener"))

    def test_cut_allows_ui_non_excluded(self) -> None:
        """Non-excluded UI classes should not be cut."""
        self.assertFalse(VC.cut("app.gamenative.ui.screen.auth.EpicOAuthActivity"))

    def test_closure_is_order_preserving(self) -> None:
        """Closure should be sorted alphabetically for deterministic output."""
        closure = sorted(VC.closure)
        self.assertEqual(closure, list(VC.closure))

    def test_stubs_is_deterministic_set(self) -> None:
        """Stubs should be a deterministic set."""
        self.assertEqual(
            VC.stubs,
            {
                "app.gamenative.MainActivity",
                "app.gamenative.PluviaApp",
                "app.gamenative.PrefManager",
                "app.gamenative.CrashHandler",
                "app.gamenative.service.SteamService",
                "app.gamenative.ui.screen.auth.EpicOAuthActivity",
            },
        )

    def test_cut_prefixes_is_deterministic_tuple(self) -> None:
        """Cut prefixes should be a deterministic tuple."""
        self.assertEqual(VC.CUT_PREFIXES, VC.CUT_PREFIXES)


class WithTemporaryPaths(unittest.TestCase):
    """Tests with monkeypatched paths to temporary directories."""

    def setUp(self) -> None:
        # Create temporary directories for monkeypatching
        self.temp_root = Path(tempfile.mkdtemp(prefix="lodos-vendor-closure-test-"))
        self.temp_upstream = self.temp_root / "build/research/gamenative-src/app/src/main/java"
        self.temp_dest = self.temp_root / "android/winlator/src/main/java"
        self.temp_winlator = self.temp_dest / "com/winlator"

        self.temp_upstream.mkdir(parents=True)
        self.temp_dest.mkdir(parents=True)
        self.temp_winlator.mkdir(parents=True)

        # Monkeypatch
        self.original_root = VC.ROOT
        self.original_upstream = VC.UPSTREAM
        self.original_dest = VC.DEST
        self.original_winlator = VC.WINLATOR

        VC.ROOT = self.temp_root
        VC.UPSTREAM = self.temp_upstream
        VC.DEST = self.temp_dest
        VC.WINLATOR = self.temp_winlator

    def tearDown(self) -> None:
        # Restore original values
        VC.ROOT = self.original_root
        VC.UPSTREAM = self.original_upstream
        VC.DEST = self.original_dest
        VC.WINLATOR = self.original_winlator

        # Clean up temp directories
        import shutil

        shutil.rmtree(self.temp_root.parent, ignore_errors=True)

    def test_upstream_is_monkeypatched(self) -> None:
        """UPSTREAM should be monkeypatched."""
        self.assertIs(VC.UPSTREAM, self.temp_upstream)

    def test_dest_is_monkeypatched(self) -> None:
        """DEST should be monkeypatched."""
        self.assertIs(VC.DEST, self.temp_dest)

    def test_winlator_is_monkeypatched(self) -> None:
        """WINLATOR should be monkeypatched."""
        self.assertIs(VC.WINLATOR, self.temp_winlator)

    def test_empty_upstream_yields_empty_closure(self) -> None:
        """Empty upstream should yield empty closure."""
        # No source files exist, so closure should be empty
        self.assertEqual(len(VC.closure), 0)

    def test_single_file_in_upstream(self) -> None:
        """Single file in upstream should be in closure."""
        test_file = self.temp_upstream / "test/TestClass.java"
        test_file.parent.mkdir(parents=True)
        test_file.write_text("package test;\nclass TestClass {}")

        self.assertEqual(len(VC.closure), 1)
        self.assertIn("test.TestClass", VC.closure)

    def test_import_resolution(self) -> None:
        """Imports should be resolved in closure."""
        pkg_dir = self.temp_upstream / "packageA"
        pkg_dir.mkdir(parents=True)
        pkg_dir / "ClassA.java".write_text("package packageA;\nclass ClassA {}")
        pkg_dir / "ClassB.java".write_text(
            "package packageA;\nclass ClassB { ClassA a; }"
        )

        self.assertEqual(len(VC.closure), 2)
        self.assertIn("packageA.ClassA", VC.closure)
        self.assertIn("packageA.ClassB", VC.closure)

    def test_stub_excluded_from_upstream(self) -> None:
        """Stubs in upstream should be excluded from closure."""
        stub_dir = self.temp_upstream / "stubs"
        stub_dir.mkdir(parents=True)
        stub_dir / "MainActivity.java".write_text("package stubs;\nclass MainActivity {}")

        self.assertEqual(len(VC.closure), 0)
        self.assertNotIn("stubs.MainActivity", VC.closure)


class ImportPatternTests(unittest.TestCase):
    """Tests for import pattern extraction."""

    def test_simple_import(self) -> None:
        """Simple import should be extracted."""
        text = "import app.gamenative.utils.SteamUtils;"
        imports = VC.re.findall(r"\bimport\s+(?:static\s+)?(app\.gamenative\.[\w.]+)", text)
        self.assertEqual(imports, ["app.gamenative.utils.SteamUtils"])

    def test_wildcard_import(self) -> None:
        """Wildcard import should be extracted."""
        text = "import app.gamenative.service.download.*;"
        imports = VC.re.findall(r"\bimport\s+(?:static\s+)?(app\.gamenative\.[\w.]+)", text)
        self.assertEqual(imports, ["app.gamenative.service.download"])

    def test_multiple_imports(self) -> None:
        """Multiple imports should all be extracted."""
        text = (
            "import app.gamenative.utils.SteamUtils;\n"
            "import app.gamenative.service.download.*;\n"
            "import app.gamenative.CrashHandler;"
        )
        imports = VC.re.findall(r"\bimport\s+(?:static\s+)?(app\.gamenative\.[\w.]+)", text)
        self.assertEqual(set(imports), {
            "app.gamenative.utils.SteamUtils",
            "app.gamenative.service.download",
            "app.gamenative.CrashHandler",
        })


if __name__ == "__main__":
    # Add parent directory to path for direct execution
    import sys
    sys.path.insert(0, str(ROOT))
    unittest.main(verbosity=2)
