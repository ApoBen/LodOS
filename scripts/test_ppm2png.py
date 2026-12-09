#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Unit tests for scripts/ppm2png.py (binary P6 -> PNG).

Load the module by file path: the accept script runs `python3 -I`, so the
script directory is NOT on sys.path. Inputs are tempfile-only, no repo writes.
"""

from __future__ import annotations

import importlib.util
import struct
import tempfile
import unittest
import zlib
from pathlib import Path

MODULE = Path(__file__).resolve().parent / "ppm2png.py"


def load_module():
    spec = importlib.util.spec_from_file_location("ppm2png", MODULE)
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


PPM = load_module()


def write_ppm(d: Path, w: int, h: int, rgb: bytes, header: str | None = None) -> None:
    head = header if header is not None else f"P6\n{w} {h}\n255\n"
    d.write_bytes(head.encode("ascii") + rgb)


def read_png(path: Path) -> tuple[int, int, bytes]:
    """Minimal PNG reader: parse IHDR, concatenate IDAT, decompress."""
    data = path.read_bytes()
    assert data[:8] == b"\x89PNG\r\n\x1a\n", "bad PNG signature"
    i = 8
    width = height = 0
    idat = b""
    while i < len(data):
        (length,) = struct.unpack(">I", data[i:i + 4])
        ctype = data[i + 4:i + 8]
        body = data[i + 8:i + 8 + length]
        crc = struct.unpack(">I", data[i + 8 + length:i + 12 + length])[0]
        assert crc == (zlib.crc32(ctype + body) & 0xFFFFFFFF), f"bad CRC in {ctype}"
        if ctype == b"IHDR":
            w, h, depth, color = struct.unpack(">IIBB", body[:10])
            assert depth == 8 and color == 2, "expected 8-bit RGB"
            width, height = w, h
        elif ctype == b"IDAT":
            idat += body
        i += 12 + length
    raw = zlib.decompress(idat)
    # filter bytes: our writer uses filter 0 on every row
    out = bytearray()
    stride = width * 3
    for y in range(height):
        row = raw[y * (stride + 1):(y + 1) * (stride + 1)]
        assert row[0] == 0, "expected filter 0"
        out += row[1:]
    return width, height, bytes(out)


class PpmReadTests(unittest.TestCase):
    def test_read_ppm_simple(self) -> None:
        rgb = bytes([255, 0, 0, 0, 255, 0])
        with tempfile.TemporaryDirectory() as td:
            p = Path(td) / "in.ppm"
            write_ppm(p, 2, 1, rgb)
            w, h, px = PPM.read_ppm(p)
        self.assertEqual((w, h), (2, 1))
        self.assertEqual(px, rgb)

    def test_read_ppm_comment_and_whitespace(self) -> None:
        rgb = bytes([1, 2, 3, 4, 5, 6, 7, 8, 9])
        with tempfile.TemporaryDirectory() as td:
            p = Path(td) / "in.ppm"
            # comment line before magic, extra whitespace + comment between tokens
            write_ppm(
                p, 3, 1, rgb,
                header="# generated\nP6\n  3  1 \n# maxval\n255\n",
            )
            w, h, px = PPM.read_ppm(p)
        self.assertEqual((w, h), (3, 1))
        self.assertEqual(px, rgb)

    def test_read_ppm_rejects_wrong_format(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            p = Path(td) / "bad.ppm"
            write_ppm(p, 1, 1, b"\x00\x00\x00", header="P3\n1 1\n255\n")
            with self.assertRaises(SystemExit):
                PPM.read_ppm(p)

            p2 = Path(td) / "bad2.ppm"
            write_ppm(p2, 1, 1, b"\x00\x00\x00", header="P6\n1 1\n65535\n")
            with self.assertRaises(SystemExit):
                PPM.read_ppm(p2)


class PpmToPngTests(unittest.TestCase):
    def test_write_png_signature_and_dimensions(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            out = Path(td) / "out.png"
            PPM.write_png(out, 4, 3, bytes(4 * 3 * 3))
            w, h, px = read_png(out)
        self.assertEqual((w, h), (4, 3))
        self.assertEqual(len(px), 4 * 3 * 3)
        self.assertTrue(all(b == 0 for b in px))

    def test_roundtrip_pixels(self) -> None:
        w, h = 5, 4
        rgb = bytes((x * 7 + y * 13) & 0xFF for y in range(h) for x in range(w * 3))
        with tempfile.TemporaryDirectory() as td:
            p = Path(td) / "rt.ppm"
            out = Path(td) / "rt.png"
            write_ppm(p, w, h, rgb)
            gw, gh, gpx = PPM.read_ppm(p)
            PPM.write_png(out, gw, gh, gpx)
            w2, h2, px = read_png(out)
        self.assertEqual((gw, gh), (w, h))
        self.assertEqual((w2, h2), (w, h))
        self.assertEqual(px, rgb)

    def test_cli_end_to_end(self) -> None:
        import subprocess
        import sys

        rgb = bytes((i * 37) & 0xFF for i in range(85 * 3))  # 85 px, distinct per byte
        with tempfile.TemporaryDirectory() as td:
            p = Path(td) / "cli.ppm"
            out = Path(td) / "cli.png"
            write_ppm(p, 85, 1, rgb)
            proc = subprocess.run(
                [sys.executable, "-I", str(MODULE), str(p), str(out)],
                capture_output=True, text=True, check=True,
            )
            self.assertIn("85x1", proc.stdout)
            w, h, px = read_png(out)
        self.assertEqual((w, h), (85, 1))
        self.assertEqual(px, rgb)


if __name__ == "__main__":
    unittest.main(verbosity=2)