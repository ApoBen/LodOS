import pathlib, struct, sys
data = pathlib.Path(sys.argv[2]).read_bytes()
words = struct.unpack('<%dI' % (len(data)//4), data)
with open(sys.argv[1], 'w') as f:
    f.write('#pragma once\n#include <stdint.h>\nstatic const uint32_t flow_spv[]={')
    f.write(','.join('0x%08xu' % x for x in words))
    f.write('};\nstatic const unsigned long flow_spv_size=sizeof(flow_spv);\n')
