# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Unit tests for embed.py (SPIR-V -> C header embedder).

embed.py is a top-level script (no main guard) driven via sys.argv,
so we load it by file path and exec it with patched sys.argv, using a
tempdir for all I/O. Accept runs this as `python3 -I test_embed.py`.
"""
import contextlib
import importlib.util
import io
import os
import pathlib
import re
import struct
import sys
import tempfile
import unittest

EMBED_PY = pathlib.Path(__file__).with_name('embed.py')


def run_embed(tmpdir, data, prefix_arg=None):
    """Run embed.py on `data` (bytes); return the generated header text."""
    mod_spec = importlib.util.spec_from_file_location('embed_under_test', EMBED_PY)
    assert mod_spec is not None
    spv = os.path.join(tmpdir, 'in.spv')
    out = os.path.join(tmpdir, 'out.h')
    with open(spv, 'wb') as f:
        f.write(data)
    argv = ['embed.py', out, spv]
    if prefix_arg is not None:
        argv.append(prefix_arg)

    old_argv, old_cwd = sys.argv, os.getcwd()
    sys.argv = argv
    try:
        # embed.py opens the output path with open(); chdir keeps the
        # test self-contained even if a future version uses a bare name.
        os.chdir(tmpdir)
        with contextlib.redirect_stdout(io.StringIO()):
            exec(compile(mod_spec.loader.get_source('embed_under_test'),
                     str(EMBED_PY), 'exec'),
             {'__name__': '__main__', '__file__': str(EMBED_PY)})
    finally:
        sys.argv = old_argv
        os.chdir(old_cwd)
    with open(out) as f:
        return f.read()


class TestEmbed(unittest.TestCase):
    def test_header_skeleton_default_prefix(self):
        with tempfile.TemporaryDirectory() as td:
            hdr = run_embed(td, b'\x01\x00\x00\x00\xff\xfe\xfd\xfc')
        self.assertIn('#pragma once', hdr)
        self.assertIn('#include <stdint.h>', hdr)
        self.assertIn('static const uint32_t flow_spv[]=', hdr)
        self.assertIn('0x00000001u,0xfcfdfeffu', hdr)
        self.assertIn('};', hdr)
        self.assertIn('static const unsigned long flow_spv_size=sizeof(flow_spv);', hdr)

    def test_exact_word_values(self):
        with tempfile.TemporaryDirectory() as td:
            hdr = run_embed(td, bytes([0x78, 0x56, 0x34, 0x12,
                                       0x00, 0x00, 0x00, 0x00,
                                       0xef, 0xbe, 0xad, 0xde,
                                       0x01, 0x00, 0x00, 0x80]))
        words = re.findall(r'0x[0-9a-f]{8}u', hdr)
        self.assertEqual(words, ['0x12345678u', '0x00000000u',
                                 '0xdeadbeefu', '0x80000001u'])

    def test_custom_prefix(self):
        with tempfile.TemporaryDirectory() as td:
            hdr = run_embed(td, b'\x00\x00\x00\x00', prefix_arg='luma')
        self.assertIn('static const uint32_t luma_spv[]=', hdr)
        self.assertIn('static const unsigned long luma_spv_size=sizeof(luma_spv);', hdr)
        self.assertNotIn('flow', hdr)

    def test_partial_word_raises(self):
        # embed.py unpacks exactly len(data)//4 words with strict struct,
        # so a trailing partial word makes it raise struct.error.
        with tempfile.TemporaryDirectory() as td:
            with self.assertRaises(struct.error):
                run_embed(td, b'\xaa\xbb\xcc\xdd\xee')

    def test_empty_input(self):
        with tempfile.TemporaryDirectory() as td:
            hdr = run_embed(td, b'')
        self.assertIn('static const uint32_t flow_spv[]=', hdr)
        self.assertIn('};', hdr)
        self.assertIn('static const unsigned long flow_spv_size=sizeof(flow_spv);', hdr)


if __name__ == '__main__':
    unittest.main()