#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Unit tests for tools/frame-stats.py against deterministic fixtures."""

from __future__ import annotations

import importlib.util
import json
import subprocess
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TOOL = ROOT / "tools" / "frame-stats.py"
FIXTURES = ROOT / "tests" / "fixtures" / "frame-stats"


def load_module():
    spec = importlib.util.spec_from_file_location("frame_stats", TOOL)
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


FS = load_module()


class FrameStatsTests(unittest.TestCase):
    def test_steady_60(self) -> None:
        rows = FS.analyze_file(FIXTURES / "01-steady-60.log")
        self.assertEqual(len(rows), 1)
        r = rows[0]
        self.assertEqual(r["src"], "lodos-wl")
        self.assertEqual(r["frames"], 121)
        self.assertEqual(r["intervals"], 120)
        self.assertAlmostEqual(r["duration_s"], 2.0, places=5)
        self.assertAlmostEqual(r["avg_fps"], 60.0, places=3)
        self.assertAlmostEqual(r["p50_ms"], 16.6667, places=3)
        self.assertAlmostEqual(r["p95_ms"], 16.6667, places=3)
        self.assertAlmostEqual(r["p99_ms"], 16.6667, places=3)
        self.assertAlmostEqual(r["max_ms"], 16.6667, places=3)
        self.assertEqual(r["jank_count"], 0)
        self.assertEqual(r["stutter_pct"], 0.0)
        self.assertEqual(r["pacing_stddev_ms"], 0.0)

    def test_steady_30_with_gpu_ms(self) -> None:
        rows = FS.analyze_file(FIXTURES / "02-steady-30.log")
        self.assertEqual(len(rows), 1)
        r = rows[0]
        self.assertEqual(r["frames"], 61)
        self.assertEqual(r["intervals"], 60)
        self.assertAlmostEqual(r["avg_fps"], 30.0, places=3)
        self.assertAlmostEqual(r["p50_ms"], 33.3333, places=3)
        self.assertAlmostEqual(r["gpu_avg_ms"], 11.5, places=4)
        self.assertEqual(r["jank_count"], 0)

    def test_jittery_stutter_and_multi_source(self) -> None:
        rows = FS.analyze_file(FIXTURES / "03-jittery-stutter.log")
        by_src = {r["src"]: r for r in rows}
        self.assertEqual(set(by_src.keys()), {"lodos-wl", "vk-bridge"})

        wl = by_src["lodos-wl"]
        self.assertEqual(wl["frames"], 21)
        self.assertEqual(wl["intervals"], 20)
        self.assertAlmostEqual(wl["p50_ms"], 16.0, places=4)
        self.assertAlmostEqual(wl["max_ms"], 64.0, places=4)
        self.assertEqual(wl["jank_count"], 2)
        self.assertAlmostEqual(wl["stutter_pct"], 10.0, places=4)
        # 18 * 16 + 48 + 64 = 400 ms across 20 intervals -> mean = 20.0 ms -> 50.0 fps
        self.assertAlmostEqual(wl["avg_fps"], 50.0, places=4)
        self.assertGreater(wl["pacing_stddev_ms"], 12.0)

        vk = by_src["vk-bridge"]
        self.assertEqual(vk["frames"], 6)
        self.assertAlmostEqual(vk["avg_fps"], 62.5, places=4)
        self.assertEqual(vk["jank_count"], 0)

    def test_glmark2_snippet(self) -> None:
        rows = FS.analyze_file(FIXTURES / "04-glmark2-snippet.log")
        self.assertEqual(len(rows), 1)
        r = rows[0]
        self.assertEqual(r["src"], "glmark2")
        self.assertEqual(r["frames"], 6)
        self.assertAlmostEqual(r["p50_ms"], 18.0, places=4)
        self.assertAlmostEqual(r["max_ms"], 40.0, places=4)
        self.assertEqual(r["jank_count"], 1)
        # mean = (16+16+16+20+20+40)/6 = 128/6 = 21.3333 ms -> avg_fps = 46.875
        self.assertAlmostEqual(r["avg_fps"], 46.875, places=3)

    def test_gfxinfo_framestats(self) -> None:
        rows = FS.analyze_file(FIXTURES / "05-gfxinfo-framestats.txt")
        self.assertEqual(len(rows), 1)
        r = rows[0]
        self.assertEqual(r["src"], "gfxinfo")
        self.assertEqual(r["frames"], 11)
        self.assertEqual(r["intervals"], 10)
        self.assertAlmostEqual(r["p50_ms"], 16.0, places=4)
        self.assertAlmostEqual(r["max_ms"], 40.0, places=4)
        self.assertEqual(r["jank_count"], 1)
        self.assertAlmostEqual(r["stutter_pct"], 10.0, places=4)

    def test_compare_cli_json_and_text(self) -> None:
        proc = subprocess.run(
            [
                sys.executable,
                "-I",
                str(TOOL),
                "--compare",
                str(FIXTURES / "01-steady-60.log"),
                str(FIXTURES / "02-steady-30.log"),
                "--json",
            ],
            capture_output=True,
            text=True,
            check=True,
        )
        data = json.loads(proc.stdout)
        self.assertAlmostEqual(data["deltas"]["avg_fps"]["a"], 60.0, places=2)
        self.assertAlmostEqual(data["deltas"]["avg_fps"]["b"], 30.0, places=2)
        self.assertAlmostEqual(data["deltas"]["avg_fps"]["delta_pct"], -50.0, places=1)

        proc_txt = subprocess.run(
            [
                sys.executable,
                "-I",
                str(TOOL),
                "--compare",
                str(FIXTURES / "01-steady-60.log"),
                str(FIXTURES / "03-jittery-stutter.log"),
            ],
            capture_output=True,
            text=True,
            check=True,
        )
        self.assertIn("DELTA%", proc_txt.stdout)
        self.assertIn("jank_count", proc_txt.stdout)


if __name__ == "__main__":
    unittest.main(verbosity=2)
