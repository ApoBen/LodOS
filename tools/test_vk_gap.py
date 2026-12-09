#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Unit tests for tools/vk-gap.py verdict logic (stdlib unittest)."""

from __future__ import annotations

import importlib.util
import io
import json
import re
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TOOL = ROOT / "tools" / "vk-gap.py"
REQ = ROOT / "data" / "vk-requirements" / "dxvk-2.7.1.json"


def load_module():
    spec = importlib.util.spec_from_file_location("vk_gap", TOOL)
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


VK = load_module()
REQUIREMENTS = json.loads(REQ.read_text(encoding="utf-8"))


def verdict(dump: dict) -> tuple[str, int, int]:
    """Run check() against a temp device dump; return (init, missing, unknown)."""
    with tempfile.TemporaryDirectory() as td:
        path = Path(td) / "device.json"
        path.write_text(json.dumps(dump), encoding="utf-8")
        dev = VK.load_device(path)
        buf = io.StringIO()
        with redirect_stdout(buf):
            VK.check(REQ, dev)
    line = next(l for l in buf.getvalue().splitlines() if l.startswith("VERDICT "))
    m = re.search(r"init=(\w+) missing=(\d+) unknown=(\d+)", line)
    assert m, line
    return m.group(1), int(m.group(2)), int(m.group(3))


def synthetic(extensions: list[str], features: list[str]) -> dict:
    return {"synthetic_all": True, "extensions": extensions, "features": features}


class VkGapTests(unittest.TestCase):
    def test_all_required_supported(self) -> None:
        line = verdict(synthetic(REQUIREMENTS["extensions_required"],
                                 REQUIREMENTS["features_required"]))
        self.assertEqual(line, ("yes", 0, 0))

    def test_missing_required_extension_fails_init(self) -> None:
        exts = [e for e in REQUIREMENTS["extensions_required"] if e != "VK_KHR_swapchain"]
        line = verdict(synthetic(exts, REQUIREMENTS["features_required"]))
        self.assertEqual(line, ("no", 1, 0))

    def test_unknown_extension_and_feature_names(self) -> None:
        # Real-format dump: required extensions present, an unknown extension name,
        # but most required features absent from the dump -> unknown, not missing.
        feats = {f: True for f in REQUIREMENTS["features_required"][:5]}
        dump = {"devices": [{
            "deviceName": "fake",
            "apiVersion": "1.3.280",
            "extensions": REQUIREMENTS["extensions_required"] + ["VK_FAKE_unknown_ext"],
            "VkPhysicalDeviceFeatures10": feats,
        }]}
        init, missing, unknown = verdict(dump)
        self.assertEqual((init, missing), ("no", 0))
        self.assertGreater(unknown, 0)


if __name__ == "__main__":
    unittest.main(verbosity=2)
