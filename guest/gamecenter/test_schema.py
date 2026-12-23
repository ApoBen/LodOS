#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Unit tests for lodos_gamecenter/schema.py (stdlib unittest, no repo writes)."""

from __future__ import annotations

import importlib.util
import json
import sys
import tempfile
import unittest
from pathlib import Path

GC_DIR = Path(__file__).resolve().parent
if str(GC_DIR) not in sys.path:
    sys.path.insert(0, str(GC_DIR))

from lodos_gamecenter import schema  # noqa: E402


class ApplySettingTests(unittest.TestCase):
    def test_defaults_and_valid_values(self) -> None:
        p = schema.GameCenterProfile()
        d = p.to_dict()
        self.assertEqual(d["resolution"], "1280x720")
        self.assertEqual(d["mangohud"], True)
        self.assertEqual(d["fpsCap"], 60)  # frame limit is on unless the player turns it off

        p2 = schema.apply_setting(p, "resolution", "1920x1080")
        self.assertEqual(p2.resolution, "1920x1080")
        # original profile untouched (apply_setting returns a copy)
        self.assertEqual(p.resolution, "1280x720")

        p3 = schema.apply_setting(p2, "fpsCap", "60")
        self.assertEqual(p3.fpsCap, 60)
        p4 = schema.apply_setting(p3, "upscaleMode", "FSR")
        self.assertEqual(p4.upscaleMode, "fsr")
        p5 = schema.apply_setting(p4, "mangohud", "off")
        self.assertFalse(p5.mangohud)

    def test_invalid_values_raise(self) -> None:
        p = schema.GameCenterProfile()
        with self.assertRaises(ValueError):
            schema.apply_setting(p, "resolution", "4000x3000")
        with self.assertRaises(ValueError):
            schema.apply_setting(p, "fpsCap", 999)
        with self.assertRaises(ValueError):
            schema.apply_setting(p, "emulator", "Dolphin")
        with self.assertRaises(ValueError):
            schema.apply_setting(p, "mangohud", "maybe")
        with self.assertRaises(KeyError):
            schema.apply_setting(p, "noSuchKey", 1)

    def test_cpu_list_and_controls_profile_id(self) -> None:
        p = schema.GameCenterProfile()
        p2 = schema.apply_setting(p, "cpuList", "all")
        self.assertEqual(p2.cpuList, "")
        p3 = schema.apply_setting(p, "cpuList", "6,7")
        self.assertEqual(p3.cpuList, "6,7")
        with self.assertRaises(ValueError):
            schema.apply_setting(p, "cpuList", "0-3")
        p4 = schema.apply_setting(p, "controlsProfileId", "4")
        self.assertEqual(p4.controlsProfileId, 4)
        with self.assertRaises(ValueError):
            schema.apply_setting(p, "controlsProfileId", 42)


class FromDictTests(unittest.TestCase):
    def test_roundtrip_via_tempfile_json(self) -> None:
        p = schema.GameCenterProfile()
        p = schema.apply_setting(p, "resolution", "1600x900")
        p = schema.apply_setting(p, "dxvkVersion", "2.6.1-gplasync")
        p = schema.apply_setting(p, "emulator", "Box64")
        d = p.to_dict()
        with tempfile.NamedTemporaryFile(
            "w", suffix=".json", delete=False
        ) as f:
            json.dump(d, f)
            path = f.name
        try:
            with open(path, encoding="utf-8") as f:
                raw = json.load(f)
        finally:
            Path(path).unlink()
        q = schema.GameCenterProfile.from_dict(raw)
        self.assertEqual(q, p)

    def test_from_dict_defaults_and_ignores_unknown(self) -> None:
        self.assertEqual(schema.GameCenterProfile.from_dict(None),
                         schema.GameCenterProfile())
        self.assertEqual(schema.GameCenterProfile.from_dict({}),
                         schema.GameCenterProfile())
        r = schema.GameCenterProfile.from_dict(
            {"resolution": "800x600", "bogus": 1})
        self.assertEqual(r.resolution, "800x600")
        self.assertFalse(hasattr(r, "bogus"))


class LaunchArgsAndSummaryTests(unittest.TestCase):
    def test_launch_args_env_mapping(self) -> None:
        p = schema.GameCenterProfile()
        out = schema.profile_to_launch_args(p)
        env = out["env"]
        self.assertEqual(env["HODLL"], "libwow64fex.dll")
        self.assertEqual(env["MANGOHUD"], "1")
        self.assertEqual(env["DXVK_FRAME_RATE"], "60")
        unlimited = schema.profile_to_launch_args(schema.apply_setting(p, "fpsCap", 0))["env"]
        self.assertNotIn("DXVK_FRAME_RATE", unlimited)
        self.assertNotIn("WRAPPER_VMEM_MAX_SIZE", env)
        self.assertEqual(out["profile"]["resolution"], "1280x720")

        q = schema.apply_setting(p, "fpsCap", 120)
        q = schema.apply_setting(q, "mangohud", False)
        q = schema.apply_setting(q, "videoMemorySize", "2048")
        q = schema.apply_setting(q, "emulator", "Box64")
        env2 = schema.profile_to_launch_args(q)["env"]
        self.assertEqual(env2["DXVK_FRAME_RATE"], "120")
        self.assertEqual(env2["MANGOHUD_CONFIG"], "fps_limit=120")
        self.assertNotIn("MANGOHUD", env2)
        self.assertEqual(env2["WRAPPER_VMEM_MAX_SIZE"], "2048")
        self.assertEqual(env2["HODLL"], "wowbox64.dll")

    def test_summarize_profile(self) -> None:
        p = schema.GameCenterProfile()
        self.assertEqual(schema.summarize_profile(p), "1280x720 · FEXCore · MangoHud · 60 FPS")
        t = schema.apply_setting(p, "vulkanDriver", "turnip")
        self.assertIn("Turnip", schema.summarize_profile(t))
        self.assertEqual(schema.profile_to_launch_args(t)["profile"]["vulkanDriver"], "turnip")
        with self.assertRaises(ValueError):
            schema.apply_setting(p, "vulkanDriver", "x")
        q = schema.apply_setting(p, "dxvkVersion", "2.4.1-gplasync")
        q = schema.apply_setting(q, "fpsCap", 30)
        s = schema.summarize_profile(q)
        self.assertIn("DXVK 2.4.1-gplasync", s)
        self.assertIn("30 FPS", s)


if __name__ == "__main__":
    unittest.main(verbosity=2)