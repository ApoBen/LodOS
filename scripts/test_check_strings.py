#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Unit tests for scripts/check-strings.py against deterministic tempdir fixtures."""

from __future__ import annotations

import importlib.util
import sys
import tempfile
import unittest
from pathlib import Path
from xml.etree.ElementTree import Element, SubElement, ElementTree

ROOT = Path(__file__).resolve().parent.parent
SCRIPT = ROOT / "scripts" / "check-strings.py"


def load_module():
    spec = importlib.util.spec_from_file_location("check_strings", SCRIPT)
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


CS = load_module()

XML_OK = '<resources><string name="a">A</string><string name="b">B</string></resources>'


def write_strings(res_dir: Path, locale: str, names: list[str]) -> Path:
    d = res_dir / ("values" if locale == "" else f"values-{locale}")
    d.mkdir(parents=True, exist_ok=True)
    f = d / "strings.xml"
    root = Element("resources")
    for n in names:
        SubElement(root, "string", {"name": n}).text = n.upper()
    ElementTree(root).write(f, encoding="unicode", xml_declaration=True)
    return f


class CheckStringsTests(unittest.TestCase):
    def test_keys_helper_parses_string_elements_only(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            f = write_strings(Path(tmp), "", ["a", "b"])
            self.assertEqual(CS.keys(f), {"a", "b"})

    def test_parity_ok_and_missing_default(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            res = Path(tmp) / "res"
            write_strings(res, "", ["a", "b"])
            write_strings(res, "tr", ["a", "b"])
            argv = sys.argv
            try:
                sys.argv = ["check-strings.py", str(res)]
                self.assertEqual(CS.main(), 0)
                # missing default strings.xml -> rc 1
                sys.argv = ["check-strings.py", str(Path(tmp) / "nope")]
                self.assertEqual(CS.main(), 1)
            finally:
                sys.argv = argv

    def test_missing_and_extra_keys_fail(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            res = Path(tmp) / "res"
            write_strings(res, "", ["a", "b", "c"])
            write_strings(res, "tr", ["a", "b", "zz"])
            argv = sys.argv
            try:
                sys.argv = ["check-strings.py", str(res)]
                self.assertEqual(CS.main(), 1)
            finally:
                sys.argv = argv

    def test_locale_dir_without_strings_xml_fails(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            res = Path(tmp) / "res"
            write_strings(res, "", ["a"])
            (res / "values-fr").mkdir()
            argv = sys.argv
            try:
                sys.argv = ["check-strings.py", str(res)]
                self.assertEqual(CS.main(), 1)
            finally:
                sys.argv = argv


if __name__ == "__main__":
    unittest.main(verbosity=2)