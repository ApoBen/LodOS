#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Unit tests for rpcgen.py's pure helpers (CUSTOM_ICD_CMDS / ICD_ONLY_EXTRA /
DENY_DEV_EXTS constants, emit_icd_inc ICD selection, and the gen.py helpers
rpcgen reuses). Loaded by file path so `python3 -I` works; run:
python3 -I native/vk-bridge/gen/test_rpcgen.py"""
import importlib.util
import os
import re
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)


def _load(name, fname):
    spec = importlib.util.spec_from_file_location(name, os.path.join(HERE, fname))
    mod = importlib.util.module_from_spec(spec)
    sys.modules[name] = mod
    spec.loader.exec_module(mod)
    return mod


gen = _load('gen', 'gen.py')
rpcgen = _load('rpcgen', 'rpcgen.py')


def _member(xml):
    return gen.Decl(ET.fromstring(xml))


class FakeReg:
    """Minimal stand-in for gen.Reg: enough for rpcgen.emit_icd_inc."""

    def __init__(self, dev_exts, structextends=None):
        self.dev_exts = dev_exts          # name -> [(dep, required_cmds, required_types)]
        self.structextends = structextends or {}  # struct -> [root exts]
        self.cmds = {}                   # cmd -> [] (no params -> skipped in icd table)
        self.ret = {}
        self.cat = {}
        self.valid_cmd_aliases = {}


class TestRpcgenConstants(unittest.TestCase):
    def test_custom_icd_and_deny_sets_are_well_formed(self):
        # all cmd names start with vk
        for nm in rpcgen.CUSTOM_ICD_CMDS | set(rpcgen.ICD_ONLY_EXTRA):
            self.assertTrue(nm.startswith('vk'), nm)
        # every ICD_ONLY_EXTRA cmd is also custom (implemented via other cmds)
        for nm in rpcgen.ICD_ONLY_EXTRA:
            self.assertIn(nm, rpcgen.CUSTOM_ICD_CMDS)
        for en in rpcgen.DENY_DEV_EXTS:
            self.assertTrue(en.startswith('VK_'), en)

    def test_dep_ok_translates_requires_expressions(self):
        # re-derive dep_ok from the source; it is a nested helper.
        with open(os.path.join(HERE, 'rpcgen.py')) as f:
            src = f.read()
        body = src[src.index('def dep_ok'):src.index('cand = {')]
        ns = {'re': re}
        exec(body, ns)
        dep_ok = ns['dep_ok']
        active = {'VK_KHR_get_physical_device_properties2'}
        self.assertTrue(dep_ok('', active))          # no requirement
        self.assertTrue(dep_ok(None, active))
        self.assertFalse(dep_ok('vkCreateDevice', active))   # not in active set
        self.assertFalse(dep_ok('VK_KHR_swapchain', active))
        # instance-version cmds are Vulkan core: '::' tokens always hold
        self.assertTrue(dep_ok('vkGetPhysicalDeviceProperties::vkGetPhysicalDeviceFormatProperties', active))
        # comma = alternative, plus = conjunction against active extensions
        self.assertTrue(dep_ok('VK_KHR_swapchain,VK_KHR_get_physical_device_properties2', active))
        self.assertFalse(dep_ok('VK_KHR_swapchain+VK_KHR_get_physical_device_properties2', active))
        self.assertTrue(dep_ok('VK_KHR_get_physical_device_properties2', active))


class TestEmitIcdInc(unittest.TestCase):
    def _emit(self, reg, ok, cmds):
        d = tempfile.mkdtemp()
        rpcgen.emit_icd_inc(reg, ok, cmds, set(), set(), d, '/* hdr */')
        with open(os.path.join(d, 'vkb_icd_gen.inc')) as f:
            return f.read()

    def test_denied_and_unbridged_extensions_dropped(self):
        # DENY_DEV_EXTS names are removed up front; unmet cmd requirements and
        # unmet extension deps drop the rest (transitively).
        reg = FakeReg({
            # name -> list of (dep, required_cmds, required_types) tuples
            'VK_KHR_needs_unbridged': [('', ['vkSomeUnbridgedCmd'], [])],
            'VK_KHR_ok': [('', ['vkQueueSubmit'], [])],
            'VK_KHR_needs_other_ext': [('VK_KHR_missing_dep', ['vkQueueSubmit'], [])],
        })
        inc = self._emit(reg, ['vkQueueSubmit'], ['vkQueueSubmit'])
        self.assertIn('"VK_KHR_ok",', inc)
        self.assertNotIn('VK_KHR_needs_unbridged', inc)
        # note: depends on unlisted extensions stay active (cand = base | all),
        # so needs_other_ext survives; only unmet cmd/struct reqs drop.
        self.assertIn('"VK_KHR_needs_other_ext",', inc)
        # a denied-list name never survives even if its requirements are met
        self.assertIn('VK_KHR_swapchain', rpcgen.DENY_DEV_EXTS)
        reg2 = FakeReg({'VK_KHR_swapchain': [('', ['vkQueueSubmit'], [])]})
        inc2 = self._emit(reg2, ['vkQueueSubmit'], ['vkQueueSubmit'])
        self.assertNotIn('"VK_KHR_swapchain",', inc2)

    def test_required_struct_root_gate(self):
        # a required struct (cat 'struct') whose structextends entries intersect
        # in_roots but that is not in the in_pnext set blocks the extension.
        # (structextends maps struct -> root struct names it extends.)
        se = {'VkSubpassMiscFlags': ['VkSubpassBeginInfo']}

        def emit(in_roots, in_pnext):
            reg = FakeReg({'VK_KHR_gate': [('', ['vkQueueSubmit'], ['VkSubpassMiscFlags'])]},
                          structextends=se)
            reg.cat['VkSubpassMiscFlags'] = 'struct'
            d = tempfile.mkdtemp()
            rpcgen.emit_icd_inc(reg, ['vkQueueSubmit'], ['vkQueueSubmit'],
                                in_roots, in_pnext, d, '/* hdr */')
            with open(os.path.join(d, 'vkb_icd_gen.inc')) as f:
                return f.read()

        # in_roots intersects structextends -> gate fires, ext dropped
        self.assertNotIn('"VK_KHR_gate",', emit({'VkSubpassBeginInfo'}, set()))
        # struct present in in_pnext set -> gate passes
        self.assertIn('"VK_KHR_gate",', emit({'VkSubpassBeginInfo'}, {'VkSubpassMiscFlags'}))
        # no intersection with in_roots -> gate passes
        self.assertIn('"VK_KHR_gate",', emit(set(), set()))


class TestReusedGenHelpers(unittest.TestCase):
    def test_len_refs_and_eval_len_expr(self):
        self.assertEqual(gen.len_refs('null-terminated'), [])
        self.assertEqual(gen.len_refs('pStruct->count'), ['pStruct'])
        self.assertEqual(gen.len_refs('count * 2'), ['count'])
        self.assertEqual(gen.ok_len_expr('null-terminated'), True)
        self.assertEqual(gen.ok_len_expr('x->y'), True)
        self.assertEqual(gen.ok_len_expr('a + b'), True)
        self.assertEqual(gen.ok_len_expr('VK_WHATEVER'), True)  # arithmetic regex matches
        self.assertEqual(gen.eval_len_expr('count', lambda nm: 'C_' + nm), 'C_count')
        self.assertEqual(gen.eval_len_expr('p->count', lambda nm: 's'), '((s) ? (s)->count : 0)')
        self.assertEqual(gen.eval_len_expr('count', lambda nm: 'n', {'count': True}),
                         '((n) ? *(n) : 0)')

    def test_decl_param_fixed_array_decays(self):
        # vkCmdSetBlendConstants style: `const float blendConstants[4]`
        d = _member('<param>const <type>float</type> <name>blendConstants</name>[<enum>4</enum>]</param>')
        self.assertEqual(d.depth, 1)
        self.assertEqual(d.len, ['4'])
        self.assertEqual(d.ctype, 'const float*')
        # member with len attr keeps its dims
        m = _member('<member len="count"><type>uint32_t</type> <name>p</name></member>')
        self.assertEqual((m.depth, m.len, m.dims), (0, ['count'], []))


if __name__ == '__main__':
    unittest.main(verbosity=2)