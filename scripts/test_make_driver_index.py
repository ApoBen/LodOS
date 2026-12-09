#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Unit tests for scripts/make-driver-index.py using tempfile fixtures."""

from __future__ import annotations

import importlib.util
import io
import json
import os
import sys
import tarfile
import tempfile
import unittest
from contextlib import redirect_stderr
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCRIPT = ROOT / "scripts" / "make-driver-index.py"


def load_module():
    spec = importlib.util.spec_from_file_location("make_driver_index", SCRIPT)
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


MDI = load_module()


def _make_tarball(path, top, manifest=None):
    """Create a *.tar.gz with <top>/manifest.json (if manifest is not None)."""
    with tarfile.open(path, "w:gz") as tf:
        if manifest is not None:
            data = json.dumps(manifest).encode("utf-8")
            info = tarfile.TarInfo(name="%s/manifest.json" % top)
            info.size = len(data)
            tf.addfile(info, io.BytesIO(data))
        payload = b"x" * 16
        info = tarfile.TarInfo(name="%s/libfoo.so" % top)
        info.size = len(payload)
        tf.addfile(info, io.BytesIO(payload))


GOOD_MANIFEST = {
    "name": "vulkan-driver",
    "lib_sha256": "deadbeef",
    "source_repo": "https://example.com/repo.git",
    "source_commit": "abcdef1234567890",
    "license": "MIT",
    "arch": "arm64-v8a",
}


class MakeDriverIndexTests(unittest.TestCase):
    def test_read_manifest_valid(self) -> None:
        with tempfile.TemporaryDirectory() as d:
            tb = os.path.join(d, "good.tar.gz")
            _make_tarball(tb, "vulkan-driver", GOOD_MANIFEST)
            data = MDI.read_manifest(tb)
            self.assertIsNotNone(data)
            self.assertEqual(data["name"], "vulkan-driver")
            self.assertEqual(data["lib_sha256"], "deadbeef")

    def test_read_manifest_no_manifest_warns(self) -> None:
        with tempfile.TemporaryDirectory() as d:
            tb = os.path.join(d, "empty.tar.gz")
            _make_tarball(tb, "no-manifest-here", None)
            err = io.StringIO()
            with redirect_stderr(err):
                self.assertIsNone(MDI.read_manifest(tb))
            self.assertIn("no <top>/manifest.json", err.getvalue())

    def test_read_manifest_missing_required_key(self) -> None:
        with tempfile.TemporaryDirectory() as d:
            tb = os.path.join(d, "bad.tar.gz")
            # manifest without lib_sha256 -> rejected
            _make_tarball(tb, "drv", {"name": "only-name"})
            err = io.StringIO()
            with redirect_stderr(err):
                self.assertIsNone(MDI.read_manifest(tb))
            self.assertIn("lacks name/lib_sha256", err.getvalue())

    def test_main_builds_index(self) -> None:
        with tempfile.TemporaryDirectory() as d:
            _make_tarball(os.path.join(d, "a.tar.gz"), "alpha", GOOD_MANIFEST)
            # a tarball without a manifest must be skipped
            _make_tarball(os.path.join(d, "skip.tar.gz"), "beta", None)
            err = io.StringIO()
            with redirect_stderr(err):
                rc = MDI.main([d, "--base-url", "https://example.com/drv"])
            self.assertEqual(rc, 0)
            self.assertIn("skipping", err.getvalue())

            index_path = os.path.join(d, "drivers-index.json")
            self.assertTrue(os.path.isfile(index_path))
            with open(index_path, encoding="utf-8") as f:
                index = json.load(f)
            self.assertEqual(index["schema"], 1)
            self.assertEqual(len(index["drivers"]), 1)
            entry = index["drivers"][0]
            self.assertEqual(entry["file"], "a.tar.gz")
            self.assertEqual(entry["url"], "https://example.com/drv/a.tar.gz")
            self.assertEqual(entry["size"], os.path.getsize(os.path.join(d, "a.tar.gz")))
            self.assertEqual(len(entry["sha256"]), 64)
            self.assertEqual(entry["name"], "vulkan-driver")
            self.assertEqual(entry["license"], "MIT")

    def test_main_no_valid_tarball(self) -> None:
        with tempfile.TemporaryDirectory() as d:
            # only an invalid tarball -> exit code 2
            _make_tarball(os.path.join(d, "bad.tar.gz"), "x", {"name": "no-sha"})
            err = io.StringIO()
            with redirect_stderr(err):
                rc = MDI.main([d])
            self.assertEqual(rc, 2)
            self.assertFalse(os.path.isfile(os.path.join(d, "drivers-index.json")))

    def test_main_missing_dir(self) -> None:
        err = io.StringIO()
        with redirect_stderr(err):
            rc = MDI.main([os.path.join(tempfile.gettempdir(), "does-not-exist-xyz")])
        self.assertEqual(rc, 2)


if __name__ == "__main__":
    unittest.main(verbosity=2)