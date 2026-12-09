#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Unit tests for tools/license-audit.py against tempfile fixtures."""

from __future__ import annotations

import importlib.util
import io
import re
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TOOL = ROOT / "tools" / "license-audit.py"

GPL3_TEXT = """\
GNU GENERAL PUBLIC LICENSE
Version 3, 29 June 2007

This program is free software: you can redistribute it and/or modify it under
the terms of the GNU General Public License as published by the Free Software
Foundation, either version 3 of the License, or (at your option) any later
version.
"""

SUMMARY_RE = re.compile(
    r"^SUMMARY files=(\d+) own=(\d+) spdx=(\d+) nospdx=(\d+) "
    r"thirdparty=(\d+) unknown=(\d+) incompat=(\d+)$"
)


def load_module():
    spec = importlib.util.spec_from_file_location("license_audit", TOOL)
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


LA = load_module()


def run_audit(root: Path) -> tuple[int, str]:
    buf = io.StringIO()
    with redirect_stdout(buf):
        rc = LA.main([str(root)])
    return rc, buf.getvalue()


class LicenseAuditTests(unittest.TestCase):
    def test_gpl3_patch_dir_passes(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            comp = Path(tmp) / "patches" / "comp-a"
            comp.mkdir(parents=True)
            (comp / "LICENSE").write_text(GPL3_TEXT, encoding="utf-8")
            (comp / "0001-fix.patch").write_text("diff --git a/x b/x\n", encoding="utf-8")

            rc, out = run_audit(Path(tmp))

            self.assertEqual(rc, 0, out)
            self.assertIn("OK patches/comp-a: GPL-3.0-or-later", out)
            self.assertIn("incompat=0", out)

    def test_missing_license_is_incompat(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            comp = Path(tmp) / "patches" / "comp-b"
            comp.mkdir(parents=True)
            (comp / "0001-fix.patch").write_text("diff --git a/x b/x\n", encoding="utf-8")

            rc, out = run_audit(Path(tmp))

            self.assertEqual(rc, 2, out)
            self.assertIn("INCOMPAT patches/comp-b: missing", out)
            self.assertIn("incompat=1", out)

    def test_summary_line_format(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            comp = Path(tmp) / "patches" / "comp-a"
            comp.mkdir(parents=True)
            (comp / "LICENSE").write_text(GPL3_TEXT, encoding="utf-8")
            (comp / "0001-fix.patch").write_text("diff --git a/x b/x\n", encoding="utf-8")

            _, out = run_audit(Path(tmp))
            summary = [line for line in out.splitlines() if line.startswith("SUMMARY ")]

            self.assertEqual(len(summary), 1)
            m = SUMMARY_RE.match(summary[0])
            self.assertIsNotNone(m, summary[0])
            # LICENSE + 0001-fix.patch = 2 tracked files, 1 audited component.
            self.assertEqual(m.group(1), "2")
            self.assertEqual(m.group(5), "1")


if __name__ == "__main__":
    unittest.main(verbosity=2)
