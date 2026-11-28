# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
import pathlib, struct, sys
data = pathlib.Path(sys.argv[2]).read_bytes()
prefix = sys.argv[3] if len(sys.argv) > 3 else 'flow'
words = struct.unpack('<%dI' % (len(data)//4), data)
with open(sys.argv[1], 'w') as f:
    f.write('#pragma once\n#include <stdint.h>\nstatic const uint32_t %s_spv[]={' % prefix)
    f.write(','.join('0x%08xu' % x for x in words))
    f.write('};\nstatic const unsigned long %s_spv_size=sizeof(%s_spv);\n' % (prefix, prefix))
