#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Unit tests for tools/strace-gaps.py against deterministic tempfile fixtures."""

from __future__ import annotations

import importlib.util
import io
import re
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TOOL = ROOT / "tools" / "strace-gaps.py"


def load_module():
    spec = importlib.util.spec_from_file_location("strace_gaps", TOOL)
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


SG = load_module()


def run_tool(text: str) -> str:
    with tempfile.NamedTemporaryFile("w", suffix=".log", delete=False) as handle:
        handle.write(text)
        path = handle.name
    buffer = io.StringIO()
    try:
        with redirect_stdout(buffer):
            SG.main(path)
    finally:
        Path(path).unlink(missing_ok=True)
    return buffer.getvalue()


class StraceGapsTests(unittest.TestCase):
    def test_timestamp_helper(self) -> None:
        self.assertAlmostEqual(SG.timestamp("00:00:01"), 1.0, places=6)
        self.assertAlmostEqual(SG.timestamp("01:30:00.5"), 5400.5, places=6)
        self.assertAlmostEqual(SG.timestamp("00:00:02.25"), 2.25, places=6)

    def test_gap_and_block_detection(self) -> None:
        # pid 100: two reads 1.0 s apart -> gap after read(...);
        # poll(...) blocks for 0.500 s -> blocking syscall entry.
        text = (
            "100  10:00:00.000000 read(3, \"x\", 4096) = 1 <0.000012>\n"
            "100  10:00:01.000000 read(3, \"y\", 4096) = 1 <0.000015>\n"
            "100  10:00:02.000000 poll([{fd=4}], 1, -1 <unfinished ...>\n"
            "100  10:00:02.500000 <... poll resumed>) = 1 <0.500000>\n"
        )
        out = run_tool(text)
        self.assertIn("Largest gaps between consecutive syscalls per thread:", out)
        gap_lines = re.findall(r"GAP_MS=([\d.]+) PID=(\S+) AFTER=(\S+)", out)
        self.assertEqual(len(gap_lines), 1)
        self.assertAlmostEqual(float(gap_lines[0][0]), 1000.0, places=1)
        self.assertEqual(gap_lines[0][1], "100")
        self.assertTrue(gap_lines[0][2].startswith("read(3,"))
        block_lines = re.findall(r"BLOCK_MS=([\d.]+) PID=(\S+) CALL=(\S+)", out)
        # every timed line is reported as a block (two reads ~12/15 us, poll 0.5 s)
        durations = sorted(float(b[0]) for b in block_lines)
        self.assertEqual(len(durations), 3)
        self.assertAlmostEqual(durations[0], 0.01, places=1)
        self.assertAlmostEqual(durations[2], 500.0, places=1)
        poll_block = [b for b in block_lines if b[0].startswith("500")]
        self.assertEqual(poll_block[0][1], "100")

    def test_small_gaps_and_garbage_lines_ignored(self) -> None:
        text = (
            "100  10:00:00.000000 read(3, \"x\", 4096) = 1 <0.000012>\n"
            "100  10:00:00.020000 read(3, \"y\", 4096) = 1\n"
            "not a strace line\n"
            "--- SIGCHLD caught ---\n"
        )
        out = run_tool(text)
        self.assertNotIn("GAP_MS=", out)
        # no -T durations in the fixture -> no blocking syscall entries
        self.assertEqual(re.findall(r"BLOCK_MS=[1-9]", out), [])

    def test_unfinished_resumed_flow(self) -> None:
        # unfinished read -> resumed line counts the duration as syscall time,
        # not idle; a later call 0.4 s after resume still yields one gap.
        text = (
            "100  10:00:00.000000 read(3, "
            "<unfinished ...>\n"
            "100  10:00:00.250000 <... read resumed>\"x\", 4096) = 1 <0.250000>\n"
            "100  10:00:00.650000 write(1, \"z\", 1) = 1 <0.000010>\n"
        )
        out = run_tool(text)
        gap_lines = re.findall(r"GAP_MS=([\d.]+) PID=(\S+)", out)
        self.assertEqual(len(gap_lines), 1)
        # unfinished entry sets previous to resume time (0.25); the tool records
        # the gap from the unfinished-entry timestamp, so 0.65 - 0.25 = 400 ms.
        self.assertAlmostEqual(float(gap_lines[0][0]), 400.0, places=1)
        self.assertIn("read(resumed)", out.split("GAP_MS")[1].splitlines()[0])
        block_lines = re.findall(r"BLOCK_MS=([\d.]+) PID=(\S+) CALL=(\S+)", out)
        self.assertEqual(len(block_lines), 2)  # resumed read 0.25 s + write 0.01 ms
        durations = sorted(float(b[0]) for b in block_lines)
        self.assertAlmostEqual(durations[0], 0.01, places=1)
        self.assertAlmostEqual(durations[1], 250.0, places=1)

    def test_no_pid_column_defaults_to_question_mark(self) -> None:
        text = (
            "10:00:00.000000 read(3, \"x\", 4096) = 1 <0.000012>\n"
            "10:00:02.000000 read(3, \"y\", 4096) = 1 <0.000012>\n"
        )
        out = run_tool(text)
        gap_lines = re.findall(r"GAP_MS=[\d.]+ PID=(\S+)", out)
        self.assertEqual(gap_lines, ["?"])


if __name__ == "__main__":
    unittest.main(verbosity=2)