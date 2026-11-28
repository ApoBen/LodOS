#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Report whether a PE file carries ARM64EC/CHPE metadata.

usage: python3 -I tools/pe-chpe.py FILE.dll

ARM64EC and ARM64X PEs keep COFF Machine = 0x8664 (AMD64). The marker is a
non-zero CHPEMetadataPointer in the PE32+ load config directory (offset 0xC8,
a VA = ImageBase + RVA). The file is only read, never executed.

Output (one line):  <file> machine=0x.... chpe=0x.... arm64ec=yes|no
Exit: 0 for a readable PE, 2 for a non-PE file or a truncated/unreadable one.
Stdlib only (struct).
"""
import struct
import sys

LOAD_CONFIG_DIR_INDEX = 10
CHPE_PTR_OFFSET = 0xC8   # IMAGE_LOAD_CONFIG_DIRECTORY64.CHPEMetadataPointer
CHPE_PTR_END = 0xD0      # field must lie inside the directory (Size >= 0xD0)


class NotPE(Exception):
    pass


def rva_to_off(sections, rva):
    for vaddr, vsize, raw_ptr, raw_size in sections:
        span = max(vsize, raw_size)
        if vaddr <= rva < vaddr + span:
            off = raw_ptr + (rva - vaddr)
            if rva - vaddr < raw_size:
                return off
            return None  # in virtual-only area (no file bytes)
    return None


def inspect(path):
    with open(path, "rb") as f:
        data = f.read()
    if len(data) < 0x40 or data[:2] != b"MZ":
        raise NotPE("no MZ header")
    e_lfanew = struct.unpack_from("<I", data, 0x3C)[0]
    if e_lfanew + 24 > len(data) or data[e_lfanew:e_lfanew + 4] != b"PE\0\0":
        raise NotPE("no PE signature")

    coff = e_lfanew + 4
    machine, nsec, _ts, _symp, _nsym, opt_size, _chars = struct.unpack_from(
        "<HHIIIHH", data, coff)
    opt = coff + 20
    magic = struct.unpack_from("<H", data, opt)[0]
    sec_tab = opt + opt_size
    sections = []
    for i in range(nsec):
        s = sec_tab + 40 * i
        if s + 40 > len(data):
            raise NotPE("truncated section table")
        vsize, vaddr, raw_size, raw_ptr = struct.unpack_from("<IIII", data, s + 8)
        sections.append((vaddr, vsize, raw_ptr, raw_size))

    chpe = 0
    if magic == 0x20B:  # PE32+
        ndirs = struct.unpack_from("<I", data, opt + 108)[0]
        image_base = struct.unpack_from("<Q", data, opt + 24)[0]
        if ndirs > LOAD_CONFIG_DIR_INDEX:
            dd = opt + 112 + 8 * LOAD_CONFIG_DIR_INDEX
            lc_rva, lc_size = struct.unpack_from("<II", data, dd)
            if lc_rva and lc_size:
                lc_off = rva_to_off(sections, lc_rva)
                if lc_off is not None and lc_off + 4 <= len(data):
                    struct_size = struct.unpack_from("<I", data, lc_off)[0]
                    if struct_size >= CHPE_PTR_END and lc_off + CHPE_PTR_END <= len(data):
                        ptr = struct.unpack_from("<Q", data, lc_off + CHPE_PTR_OFFSET)[0]
                        if ptr and ptr >= image_base:
                            meta_rva = ptr - image_base
                            if rva_to_off(sections, meta_rva) is not None:
                                chpe = ptr
    return machine, chpe


def main(argv):
    if len(argv) != 2:
        print(__doc__.strip().splitlines()[2], file=sys.stderr)
        return 2
    path = argv[1]
    try:
        machine, chpe = inspect(path)
    except (NotPE, struct.error, OSError) as e:
        print(f"{path} not-pe: {e}", file=sys.stderr)
        return 2
    arm64ec = "yes" if chpe else "no"
    print(f"{path} machine=0x{machine:04x} chpe=0x{chpe:x} arm64ec={arm64ec}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
