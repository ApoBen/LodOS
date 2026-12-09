#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Fixture tests for scripts/check-patches.sh (T527).

Builds synthetic patch trees in tempfile dirs and checks the linter's
exit codes and messages. Never writes into the repo tree.
"""
import os
import subprocess
import tempfile
import unittest

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCRIPT = os.path.join(REPO, "scripts", "check-patches.sh")


def run_check(root):
    """Run scripts/check-patches.sh ROOT; return (exitcode, stdout)."""
    p = subprocess.run(
        ["bash", SCRIPT, root],
        capture_output=True, text=True, timeout=60,
    )
    return p.returncode, p.stdout


def write(path, content="x\n"):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        f.write(content)


class CheckPatchesTest(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.root = self._tmp.name
        self.addCleanup(self._tmp.cleanup)

    def test_valid_tree_passes(self):
        write(os.path.join(self.root, "UPSTREAM.md"),
              "# Upstream pins\n\n| project | commit | license |\n| demo | abc123 | MIT |\n")
        write(os.path.join(self.root, "patches", "demo", "README.md"),
              "# demo\n\nPatch: 0001-fix.patch\n\nwhat: fix a bug. "
              "why: reproducible crash. test: ran the suite. "
              "upstreamable: yes.\n")
        write(os.path.join(self.root, "patches", "demo", "0001-fix.patch"),
              "From abc123 mon 1 Jan 2026\n--- a/x\n+++ b/x\n@@\n-x\n+y\n")
        rc, out = run_check(self.root)
        self.assertEqual(rc, 0, f"expected exit 0, got {rc}: {out}")
        self.assertIn("patches ok 1", out)

    def test_missing_upstream_fails(self):
        write(os.path.join(self.root, "patches", "demo", "README.md"),
              "what why test upstream\n")
        rc, out = run_check(self.root)
        self.assertEqual(rc, 1)
        self.assertIn("MISSING UPSTREAM.md", out)

    def test_missing_readme_fails(self):
        write(os.path.join(self.root, "UPSTREAM.md"), "demo\n")
        write(os.path.join(self.root, "patches", "demo", "0001-fix.patch"),
              "From abc123\n")
        rc, out = run_check(self.root)
        self.assertEqual(rc, 1)
        self.assertIn("MISSING demo README.md", out)

    def test_patch_not_listed_in_readme_fails(self):
        write(os.path.join(self.root, "UPSTREAM.md"), "demo\n")
        write(os.path.join(self.root, "patches", "demo", "README.md"),
              "what why test upstream\n")
        write(os.path.join(self.root, "patches", "demo", "0001-fix.patch"),
              "From abc123\n")
        rc, out = run_check(self.root)
        self.assertEqual(rc, 1)
        self.assertIn("0001-fix.patch not listed in README.md", out)

    def test_readme_missing_section_fails(self):
        write(os.path.join(self.root, "UPSTREAM.md"), "demo\n")
        # no 'why' section
        write(os.path.join(self.root, "patches", "demo", "README.md"),
              "what: fix. test: ran. upstreamable: yes.\n")
        write(os.path.join(self.root, "patches", "demo", "0001-fix.patch"),
              "From abc123\n")
        rc, out = run_check(self.root)
        self.assertEqual(rc, 1)
        self.assertIn("lacks why", out)

    def test_project_absent_from_upstream_fails(self):
        write(os.path.join(self.root, "UPSTREAM.md"), "other\n")
        write(os.path.join(self.root, "patches", "demo", "README.md"),
              "what why test upstream\n")
        write(os.path.join(self.root, "patches", "demo", "0001-fix.patch"),
              "From abc123\n")
        rc, out = run_check(self.root)
        self.assertEqual(rc, 1)
        self.assertIn("project absent from UPSTREAM.md", out)


if __name__ == "__main__":
    unittest.main()