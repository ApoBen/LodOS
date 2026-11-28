#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Unit tests for tools/check-doc-links.py using synthetic directory trees."""

from __future__ import annotations

import contextlib
import importlib.util
import io
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TOOL = ROOT / "tools" / "check-doc-links.py"


def load_module():
    spec = importlib.util.spec_from_file_location("check_doc_links", TOOL)
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


CDL = load_module()


class CheckDocLinksTests(unittest.TestCase):
    def setUp(self) -> None:
        self._td = tempfile.TemporaryDirectory()
        self.root = Path(self._td.name)

    def tearDown(self) -> None:
        self._td.cleanup()

    def write(self, rel: str, text: str) -> Path:
        p = self.root / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(text, encoding="utf-8")
        return p

    def test_valid_files_anchors_and_turkish_slugs(self) -> None:
        self.write(
            "README.md",
            "\n".join(
                [
                    "# Ana Sayfa",
                    "[Target](docs/guide.md#türkçe-başlık-ğüşiıöç)",
                    "[Dup](docs/guide.md#tekrar-1)",
                    "[Line](docs/code.txt#L2)",
                    "[Ext](https://example.org/docs)",
                    "```markdown",
                    "[IgnoreFence](missing_in_fence.md)",
                    "```",
                    "Inline `[IgnoreInline](missing_inline.md)` stays ignored.",
                ]
            ),
        )
        self.write(
            "docs/guide.md",
            "\n".join(
                [
                    "# Türkçe Başlık: ĞüşİıÖç!",
                    "## Tekrar",
                    "## Tekrar",
                    "[Back](../README.md#ana-sayfa)",
                ]
            ),
        )
        self.write("docs/code.txt", "line1\nline2\nline3\n")
        self.write(
            "docs/site/index.html",
            '<a href="index.html#sec1">ok</a><section id="sec1"></section><img src="img/pic.png">',
        )
        self.write("docs/site/img/pic.png", "PNG")
        # orch/ and third_party/ must be skipped even with broken links
        self.write("orch/T1.md", "[bad](nonexistent.md)")
        self.write("third_party/README.md", "[bad](nonexistent.md)")

        checked, broken = CDL.check_links(self.root)
        self.assertEqual(broken, [])
        self.assertEqual(checked, 7)
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(CDL.main([str(self.root)]), 0)

    def test_broken_file_anchor_html_and_url_reported(self) -> None:
        self.write(
            "index.md",
            "\n".join(
                [
                    "[MissingFile](nope.md)",
                    "[MissingAnchor](target.md#wrong-heading)",
                    "[BadLine](target.md#L99)",
                    "[BadUrl](https:///no-host)",
                ]
            ),
        )
        self.write("target.md", "# Real Heading\nline 2\n")
        self.write(
            "docs/site/index.html",
            '<a href="#missing-id">x</a><img src="missing.png">',
        )

        checked, broken = CDL.check_links(self.root)
        self.assertEqual(checked, 6)
        self.assertEqual(len(broken), 6)
        joined = "\n".join(broken)
        self.assertIn("missing file", joined)
        self.assertIn("missing anchor #wrong-heading", joined)
        self.assertIn("out of range", joined)
        self.assertIn("missing host in URL", joined)
        self.assertIn("missing id #missing-id", joined)
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(CDL.main([str(self.root)]), 1)


if __name__ == "__main__":
    unittest.main(verbosity=2)
