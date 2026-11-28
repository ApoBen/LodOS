#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Turn compiled SPIR-V files into a private C header."""
import pathlib
import struct
import sys

out = pathlib.Path(sys.argv[1])
parts = ["/* Generated from build-local SPIR-V. */\n#pragma once\n#include <stdint.h>\n"]
for name, filename in (("easu", sys.argv[2]), ("rcas", sys.argv[3]), ("blend", sys.argv[4])):
    data = pathlib.Path(filename).read_bytes()
    if len(data) % 4:
        raise SystemExit(f"{filename}: SPIR-V size is not word aligned")
    words = struct.unpack("<%dI" % (len(data) // 4), data)
    parts.append(f"static const uint32_t lodos_{name}_spv[] = {{\n")
    for i in range(0, len(words), 8):
        parts.append("  " + ", ".join(f"0x{x:08x}u" for x in words[i:i+8]) + ",\n")
    parts.append(f"}};\nstatic const unsigned long lodos_{name}_spv_size = sizeof(lodos_{name}_spv);\n")
out.write_text("".join(parts))
