#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Unit tests for tools/pe-chpe.py (synthetic PE32+, no real DLLs)."""

from __future__ import annotations

import struct
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

TOOL = Path(__file__).resolve().parent / "pe-chpe.py"


def build_pe(chpe_ptr: int) -> bytes:
    """Minimal PE32+ with one .rdata section; layout copied from scripts/selftest.sh."""
    buf = bytearray(0x400)
    buf[0:2] = b"MZ"
    struct.pack_into("<I", buf, 0x3C, 0x80)
    buf[0x80:0x84] = b"PE\0\0"
    struct.pack_into("<HHIIIHH", buf, 0x84, 0x8664, 1, 0, 0, 0, 0xF0, 0x2022)
    opt = 0x98
    struct.pack_into("<H", buf, opt, 0x20B)
    struct.pack_into("<Q", buf, opt + 24, 0x140000000)
    struct.pack_into("<I", buf, opt + 108, 16)
    struct.pack_into("<II", buf, opt + 112 + 8 * 10, 0x1000, 0xD0)
    sec = opt + 0xF0
    struct.pack_into("<8sIIII", buf, sec, b".rdata\0\0", 0x200, 0x1000, 0x200, 0x200)
    struct.pack_into("<I", buf, 0x200, 0xD0)
    struct.pack_into("<Q", buf, 0x200 + 0xC8, chpe_ptr)
    return bytes(buf)


def run_tool(tmp: Path, name: str, data: bytes | None = None) -> subprocess.CompletedProcess:
    path = tmp / name
    if data is not None:
        path.write_bytes(data)
    return subprocess.run(
        [sys.executable, "-I", str(TOOL), str(path) if data is not None else str(tmp / "missing")],
        capture_output=True,
        text=True,
    )


class PeChpeTests(unittest.TestCase):
    def test_non_pe_exits_2(self) -> None:
        with tempfile.TemporaryDirectory() as d:
            proc = run_tool(Path(d), "not-pe.bin", b"not a pe\n")
        self.assertEqual(proc.returncode, 2)
        self.assertIn("not-pe", proc.stderr)

    def test_missing_file_exits_2(self) -> None:
        with tempfile.TemporaryDirectory() as d:
            proc = run_tool(Path(d), "missing.dll")
        self.assertEqual(proc.returncode, 2)

    def test_chpe_marker_sets_arm64ec(self) -> None:
        with tempfile.TemporaryDirectory() as d:
            proc = run_tool(Path(d), "mini-chpe.dll", build_pe(0x140001100))
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertIn("machine=0x8664", proc.stdout)
        self.assertRegex(proc.stdout, r"chpe=0x140001100 arm64ec=yes$")

    def test_without_marker_sets_arm64ec_no(self) -> None:
        with tempfile.TemporaryDirectory() as d:
            proc = run_tool(Path(d), "plain.dll", build_pe(0))
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertRegex(proc.stdout, r"machine=0x8664 chpe=0x0 arm64ec=no$")


if __name__ == "__main__":
    unittest.main(verbosity=2)
