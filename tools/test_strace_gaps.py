#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Unit tests for tools/strace-gaps.py against synthetic strace -tt -T input."""

from __future__ import annotations

import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

TOOL = Path(__file__).resolve().parent / "strace-gaps.py"


def run_tool(text: str) -> str:
    with tempfile.NamedTemporaryFile("w", suffix=".log", delete=False) as stream:
        stream.write(text)
        path = stream.name
    try:
        proc = subprocess.run(
            [sys.executable, "-I", str(TOOL), path],
            capture_output=True,
            text=True,
            check=True,
        )
    finally:
        Path(path).unlink()
    return proc.stdout


class StraceGapsTests(unittest.TestCase):
    def test_gaps_and_blocking_calls(self) -> None:
        out = run_tool(
            '1234  12:00:00.000000 openat(AT_FDCWD, "/tmp/x", O_RDONLY) = 3 <0.000100>\n'
            '1234  12:00:00.250000 read(3, "abc", 3) = 3 <0.200000>\n'
            "1234  12:00:00.300000 close(3) = 0 <0.000010>\n"
        )
        self.assertIn("Largest gaps between consecutive syscalls per thread:", out)
        self.assertIn('GAP_MS=249.9 PID=1234 AFTER=openat(AT_FDCWD, "/tmp/x", O_RDONLY)', out)
        self.assertIn("Longest individual blocking syscalls:", out)
        self.assertIn('BLOCK_MS=200.0 PID=1234 CALL=read("abc", 3)', out)
        # The 40 ms gap after read(3) is below the 50 ms report threshold.
        self.assertEqual(out.count("GAP_MS="), 1)

    def test_unfinished_and_resumed_syscall(self) -> None:
        out = run_tool(
            "4321  12:00:00.000000 read(3, 0x7ffd, 4096 <unfinished ...>\n"
            "4321  12:00:00.500000 <... read resumed>) = 4096 <0.500000>\n"
            "4321  12:00:00.700000 close(3) = 0 <0.000010>\n"
        )
        self.assertIn("BLOCK_MS=500.0 PID=4321", out)
        self.assertIn("AFTER=read(resumed)", out)
        self.assertIn("GAP_MS=200.0", out)
        # The unfinished entry must not be treated as the previous syscall end.
        self.assertNotIn("GAP_MS=700.0", out)

    def test_threads_are_tracked_separately(self) -> None:
        out = run_tool(
            "111  12:00:00.000000 getpid() = 111 <0.000010>\n"
            "222  12:00:00.400000 getpid() = 222 <0.000010>\n"
            "111  12:00:00.010000 getpid() = 111 <0.000010>\n"
        )
        self.assertNotIn("GAP_MS=", out)
        self.assertIn("BLOCK_MS=", out)

    def test_pidless_lines_use_placeholder(self) -> None:
        out = run_tool(
            "12:00:00.000000 getpid() = 1 <0.000010>\n"
            "12:00:01.000000 getpid() = 1 <0.000010>\n"
        )
        self.assertIn("GAP_MS=1000.0 PID=? AFTER=getpid()", out)

    def test_no_argument_exits_with_usage(self) -> None:
        proc = subprocess.run(
            [sys.executable, "-I", str(TOOL)],
            capture_output=True,
            text=True,
        )
        self.assertNotEqual(proc.returncode, 0)
        self.assertIn("usage:", proc.stderr)


if __name__ == "__main__":
    unittest.main(verbosity=2)
