#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Unit tests for tools/device-report.py, device-info fixtures, and collector privacy filters."""

from __future__ import annotations

import importlib.util
from pathlib import Path
import re
import sys
import unittest

ROOT = Path(__file__).resolve().parent.parent
REPORT_PATH = ROOT / "tools" / "device-report.py"
SPEC = importlib.util.spec_from_file_location("device_report", REPORT_PATH)
assert SPEC and SPEC.loader
device_report = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = device_report
SPEC.loader.exec_module(device_report)

FIXTURES = ROOT / "tests" / "fixtures" / "device-info"
COLLECTOR = ROOT / "scripts" / "collect-device-info.sh"


class DeviceReportTests(unittest.TestCase):
    def _eval(self, name: str):
        text = (FIXTURES / name).read_text(encoding="utf-8")
        return device_report.evaluate_report(text)

    def test_adreno_740_tablet(self) -> None:
        r = self._eval("01-adreno-740-tablet.txt")
        self.assertTrue(r.arm64)
        self.assertTrue(r.gpu_node_accessible)
        self.assertEqual(r.gpu_family, "Adreno 7xx")
        self.assertEqual(r.verdict, "partial")
        self.assertEqual(r.driver, "turnip")

    def test_mali_g720_phone(self) -> None:
        r = self._eval("02-mali-g720-phone.txt")
        self.assertTrue(r.arm64)
        self.assertTrue(r.gpu_node_accessible)
        self.assertEqual(r.gpu_family, "Mali 5th-gen")
        self.assertEqual(r.verdict, "partial")
        self.assertEqual(r.driver, "panvk-kbase")

    def test_adreno_750_likely_phone(self) -> None:
        r = self._eval("03-adreno-750-phone.txt")
        self.assertTrue(r.arm64)
        self.assertTrue(r.gpu_node_accessible)
        self.assertEqual(r.gpu_family, "Adreno 7xx")
        self.assertEqual(r.verdict, "likely")
        self.assertEqual(r.driver, "turnip")

    def test_mali_g57_bifrost(self) -> None:
        r = self._eval("04-mali-g57-bifrost.txt")
        self.assertTrue(r.arm64)
        self.assertEqual(r.gpu_family, "Mali Bifrost")
        self.assertEqual(r.verdict, "unsupported")
        self.assertEqual(r.driver, "none")

    def test_xclipse_920(self) -> None:
        r = self._eval("05-xclipse-920-phone.txt")
        self.assertTrue(r.arm64)
        self.assertEqual(r.gpu_family, "Xclipse")
        self.assertEqual(r.verdict, "unsupported")
        self.assertEqual(r.driver, "none")

    def test_powervr(self) -> None:
        r = self._eval("06-powervr-phone.txt")
        self.assertTrue(r.arm64)
        self.assertEqual(r.gpu_family, "PowerVR")
        self.assertEqual(r.verdict, "unsupported")
        self.assertEqual(r.driver, "none")

    def test_old_32bit_android(self) -> None:
        r = self._eval("07-old-32bit-android.txt")
        self.assertFalse(r.arm64)
        self.assertEqual(r.verdict, "unsupported")
        self.assertEqual(r.driver, "none")

    def test_markdown_row_format(self) -> None:
        r = self._eval("02-mali-g720-phone.txt")
        row = device_report.format_markdown_row(r)
        self.assertTrue(row.startswith("|"))
        self.assertGreaterEqual(row.count("|"), 7)
        self.assertIn("Mali-G720", row)

    def test_collector_privacy_filters_and_clean_fixtures(self) -> None:
        script = COLLECTOR.read_text(encoding="utf-8").lower()
        for token in ("ro\\.serialno", "ro\\.boot\\.serialno", "imei", "mac", "persist\\.sys\\."):
            self.assertIn(token, script, f"collector missing privacy filter for {token}")

        for p in sorted(FIXTURES.glob("*.txt")):
            content = p.read_text(encoding="utf-8")
            self.assertNotRegex(content, re.compile(r"ro\.serialno=[A-Z0-9]{8,}", re.I))
            self.assertNotRegex(content, re.compile(r"\bro\.boot\.serialno\b", re.I))


if __name__ == "__main__":
    unittest.main()
