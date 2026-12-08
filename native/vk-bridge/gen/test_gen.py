#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Unit tests for gen.py (vk-bridge codegen): struct member ordering, the
pNext-NULL assert path for chained structs, and pNext sType case coverage in
the generated marshal output. Run: python3 -I native/vk-bridge/gen/test_gen.py"""
import os
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, '..', '..', '..'))
sys.path.insert(0, HERE)
import gen  # noqa: E402

# vk.xml comes from the pinned Vulkan-Headers checkout (build-host.sh clones it).
VKXML = os.path.join(ROOT, 'third_party', 'src', 'Vulkan-Headers', 'registry', 'vk.xml')


def have_vkxml():
    return os.path.isfile(VKXML)


def api_ok(e):
    a = e.get('api')
    return a is None or 'vulkan' in a.split(',')


@unittest.skipUnless(have_vkxml(), 'pinned Vulkan-Headers checkout missing (build-host.sh clones it)')
class TestGenReal(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.reg = gen.Reg(VKXML)
        cls.g = gen.Gen(cls.reg)
        with open(os.path.join(HERE, 'cmds_icd.txt')) as f:
            cls.cmds = [l.split('#')[0].strip() for l in f]
        cls.cmds = [c for c in cls.cmds if c]
        cls.ok, cls.bad = [], {}
        for c in cls.cmds:
            try:
                for p in cls.reg.cmds[c]:
                    cls.g.classify(p, True)
                cls.ok.append(c)
            except gen.Unsupported as ex:
                cls.bad[c] = str(ex)
        cls.in_pnext = gen.discover_in_pnext(cls.reg, cls.g)
        cls.tree = ET.parse(VKXML).getroot()

    def gen_to_tmp(self):
        """Run gen.main() end-to-end into a temp dir; return (marshal.c, test_gen.c)."""
        d = tempfile.mkdtemp()
        old = sys.argv
        sys.argv = ['gen.py', VKXML, os.path.join(HERE, 'cmds_icd.txt'), d]
        try:
            gen.main()
        finally:
            sys.argv = old
        with open(os.path.join(d, 'vkb_marshal.c')) as f:
            marsh = f.read()
        with open(os.path.join(d, 'vkb_test_gen.c')) as f:
            tgen = f.read()
        return marsh, tgen


    def test_struct_member_ordering_matches_xml(self):
        # reg.structs member order must equal vk.xml order; used structs must
        # be dep-first so enc/dec/fill/eq iterate members in wire order.
        self.assertTrue(self.in_pnext)
        for s in self.g.used_structs:
            self.assertEqual(self.reg.cat.get(s), 'struct')
            xmembers = [m for m in self.tree.find("types/type[@name='%s']" % s)
                        .findall('member') if api_ok(m)]  # reg drops non-vulkan members
            self.assertEqual([d.name for d in self.reg.structs[s]],
                             [m.find('name').text for m in xmembers])
            if s in self.in_pnext:
                self.assertEqual(self.reg.structs[s][0].name, 'sType')
                self.assertEqual(self.reg.structs[s][1].name, 'pNext')
        # topo: a member referencing struct T (value, pointer, array or fixed)
        # pulls T into used_structs via need_struct, so T is emitted no later
        # than its referencing struct; a reference to a *non-used* struct would
        # break enc/dec ordering.
        for i, s in enumerate(self.g.used_structs):
            for d in self.reg.structs[s]:
                if d.depth or not d.dims:
                    continue
                t = self.reg.res(d.base)
                try:
                    k = self.reg.kind(t)
                except gen.Unsupported:
                    continue
                if k == 'struct':
                    self.assertIn(t, self.g.used_structs[:i + 1],
                                  '%s used before %s' % (t, s))

    def test_pnext_assert_path_and_chain_wire_format(self):
        # wire contract: pNext = u8 present [+ u32 count [+ per-chain u32 sType +
        # struct body]]; unknown sType hits the assert (chains otherwise unhandled).
        marsh, tgen = self.gen_to_tmp()
        self.assertIn('uint8_t p_ = pnext != NULL;', marsh)
        self.assertIn('c_ = c_->pNext) cnt_++;', marsh)
        self.assertIn('VKB_PUT(b, n, &cnt_, 4);', marsh)
        self.assertIn('switch ((int32_t)c_->sType) {', marsh)
        self.assertIn('default: assert(0 && "vkb: unsupported pNext sType"); break;', marsh)
        self.assertIn('default: abort();', marsh)  # decode path
        # decode rebuilds the chain with pNext=NULL links
        self.assertIn('nd_->pNext = NULL;', marsh)
        self.assertIn('if (tail_) tail_->pNext = nd_; else head_ = nd_;', marsh)
        # fill helpers always NULL pNext (chains never faked in roundtrip fill)
        self.assertIn('s->pNext = NULL;', tgen)

    def test_every_handled_stype_has_a_case(self):
        # every discoverable in_pnext struct contributes its sType enum to the
        # encode + decode switches in vkb_marshal.c and the eq switch in
        # vkb_test_gen.c (2 case labels each: enc+dec in marshal, eq in tgen...
        # marshal has enc switch + dec switch; tgen has one eq switch).
        marsh, tgen = self.gen_to_tmp()
        stypes = [gen.stype_enum(self.reg, s) for s in self.in_pnext]
        self.assertTrue(all(stypes))
        self.assertEqual(len(stypes), len(set(stypes)))
        for st in stypes:
            self.assertEqual(marsh.count('case %s:' % st), 2,
                             'vkb_marshal.c: %s case count != 2 (enc+dec)' % st)
            self.assertEqual(tgen.count('case %s:' % st), 1,
                             'vkb_test_gen.c: %s case count != 1 (eq)' % st)

    def test_classify_pnext_member(self):
        # real pNext member, exactly as vk.xml spells it (gen.py uses Decl.depth,
        # not base-name, to spot pNext)
        d = gen.Decl(ET.fromstring('<member optional="true">const struct '
                                   '<type>VkBaseInStructure</type>* '
                                   '<name>pNext</name></member>'))
        self.assertEqual(d.depth, 1)
        self.assertEqual(self.g.classify(d, False), ('pnext', None))
        ms = {x.name: x for x in self.reg.structs['VkInstanceCreateInfo']}
        self.assertEqual(self.g.classify(ms['pNext'], False)[0], 'pnext')
        self.assertIn('VkInstanceCreateInfo', self.g.used_structs)  # via vkCreateInstance


if __name__ == '__main__':
    unittest.main(verbosity=2)