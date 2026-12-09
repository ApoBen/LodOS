#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Unit tests for native/lodos-fg/tools/embed_spv.py (CLI run via subprocess;
the module executes at import, so it is not exec_module'd directly)."""

from __future__ import annotations

import struct
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

TOOL = Path(__file__).resolve().parent / "embed_spv.py"


def run_tool(*args: str) -> subprocess.CompletedProcess:
    return subprocess.run(
        [sys.executable, "-I", str(TOOL), *args], capture_output=True, text=True
    )


def make_spv(tmp: Path, name: str, words: tuple[int, ...]) -> Path:
    p = tmp / name
    p.write_bytes(struct.pack("<%dI" % len(words), *words))
    return p


class EmbedSpvTests(unittest.TestCase):
    def test_generates_expected_header(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            tmp = Path(td)
            easu = make_spv(tmp, "easu.spv", (0x07230203, 1, 2, 3, 4, 5, 6, 7, 8, 9))
            rcas = make_spv(tmp, "rcas.spv", (0xAA, 0xBB, 0xCC))
            blend = make_spv(tmp, "blend.spv", (0xDD,))
            out = tmp / "spv.h"
            proc = run_tool(str(out), str(easu), str(rcas), str(blend))
            self.assertEqual(proc.returncode, 0, proc.stderr)

            text = out.read_text()
            self.assertIn("#pragma once", text)
            self.assertIn("#include <stdint.h>", text)
            # 10 words -> 8 on first row, 2 on second
            self.assertIn("static const uint32_t lodos_easu_spv[] = {\n", text)
            self.assertIn("0x07230203u, 0x00000001u, 0x00000002u, 0x00000003u", text)
            self.assertIn("0x00000009u,\n", text)
            self.assertIn("static const uint32_t lodos_rcas_spv[] = {\n", text)
            self.assertIn("0x000000aau, 0x000000bbu, 0x000000ccu,\n", text)
            self.assertIn("static const unsigned long lodos_blend_spv_size = sizeof(lodos_blend_spv);\n", text)

    def test_word_alignment_check(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            tmp = Path(td)
            easu = make_spv(tmp, "easu.spv", (1, 2))
            bad = tmp / "bad.spv"
            bad.write_bytes(b"\x01\x02\x03")  # 3 bytes: not word aligned
            blend = make_spv(tmp, "blend.spv", (4,))
            out = tmp / "spv.h"
            proc = run_tool(str(out), str(easu), str(bad), str(blend))
            self.assertNotEqual(proc.returncode, 0)
            self.assertIn("not word aligned", proc.stderr)
            self.assertFalse(out.exists())

    def test_size_values_match_input(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            tmp = Path(td)
            easu = make_spv(tmp, "easu.spv", (0x07230203,))
            rcas = make_spv(tmp, "rcas.spv", (1, 2, 3, 4, 5))
            blend = make_spv(tmp, "blend.spv", ())  # empty spv
            out = tmp / "spv.h"
            proc = run_tool(str(out), str(easu), str(rcas), str(blend))
            self.assertEqual(proc.returncode, 0, proc.stderr)

            text = out.read_text()
            self.assertIn("static const unsigned long lodos_easu_spv_size = sizeof(lodos_easu_spv);", text)
            self.assertEqual(easu.stat().st_size, 4)
            self.assertEqual(rcas.stat().st_size, 20)
            self.assertEqual(blend.stat().st_size, 0)


if __name__ == "__main__":
    unittest.main(verbosity=2)