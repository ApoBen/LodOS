#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Unit tests for tools/check-strings.py against synthetic Android res/ trees."""

from __future__ import annotations

import contextlib
import importlib.util
import io
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TOOL = ROOT / "tools" / "check-strings.py"


def load_module():
    spec = importlib.util.spec_from_file_location("check_strings", TOOL)
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


CS = load_module()


class CheckStringsTests(unittest.TestCase):
    def setUp(self) -> None:
        self._td = tempfile.TemporaryDirectory()
        self.res = Path(self._td.name)

    def tearDown(self) -> None:
        self._td.cleanup()

    def write_xml(self, locale_dir: str, body: str) -> None:
        p = self.res / locale_dir / "strings.xml"
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(f'<?xml version="1.0" encoding="utf-8"?>\n<resources>\n{body}\n</resources>\n', encoding="utf-8")

    def test_valid_translations_plurals_arrays_and_non_translatable(self) -> None:
        self.write_xml(
            "values",
            """
            <string name="app_id" translatable="false">org.lodos.app</string>
            <string name="greet">Hello %1$s (%2$d%%) {role}</string>
            <plurals name="items">
                <item quantity="one">%d item</item>
                <item quantity="other">%d items</item>
            </plurals>
            <string-array name="tabs">
                <item>Home %s</item>
                <item>Settings</item>
            </string-array>
            """,
        )
        self.write_xml(
            "values-tr",
            """
            <string name="greet">Merhaba %1$s (%%%2$d) {role}</string>
            <plurals name="items">
                <item quantity="one">%d öğe</item>
                <item quantity="other">%d öğe</item>
            </plurals>
            <string-array name="tabs">
                <item>Ana Sayfa %s</item>
                <item>Ayarlar\\\'da</item>
            </string-array>
            """,
        )

        locales, keys, missing, errors, issues = CS.check_res_dir(self.res)
        self.assertEqual(locales, 2)
        self.assertEqual(keys, 4)
        self.assertEqual(missing, 0)
        self.assertEqual(errors, 0, issues)
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(CS.main([str(self.res)]), 0)

    def test_detects_missing_extra_placeholder_and_unescaped_apostrophe(self) -> None:
        self.write_xml(
            "values",
            """
            <string name="ok_key">Value %1$s</string>
            <string name="missing_key">Missing in tr</string>
            <string name="brace_key">Hello {user}</string>
            """,
        )
        self.write_xml(
            "values-tr",
            """
            <string name="ok_key">Değer %1$d Android'in</string>
            <string name="brace_key">Merhaba {other}</string>
            <string name="extra_key">Fazla</string>
            """,
        )

        locales, keys, missing, errors, issues = CS.check_res_dir(self.res)
        self.assertEqual(locales, 2)
        self.assertEqual(keys, 3)
        self.assertEqual(missing, 1)
        self.assertGreaterEqual(errors, 4)
        joined = "\n".join(issues)
        self.assertIn("MISSING values-tr: <string name='missing_key'>", joined)
        self.assertIn("EXTRA values-tr: unknown <string name='extra_key'>", joined)
        self.assertIn("unescaped apostrophe", joined)
        self.assertIn("placeholder mismatch", joined)
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(CS.main([str(self.res)]), 1)


if __name__ == "__main__":
    unittest.main(verbosity=2)
