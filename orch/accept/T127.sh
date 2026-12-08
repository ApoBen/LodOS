#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
S=native/vk-bridge
O=build/vk-bridge/t127; mkdir -p $O
CF=(-std=c11 -O2 -g -Wall -Wextra -Werror -pthread)
gcc "${CF[@]}" $S/transport/ring.c $S/transport/sock.c $S/test/transport_test.c -o $O/transport_test >/tmp/T127.b0.log 2>&1 || { cat /tmp/T127.b0.log; exit 1; }
timeout 2m $O/transport_test >/tmp/T127.tt.log 2>&1 || { tail -20 /tmp/T127.tt.log; exit 1; }
gcc "${CF[@]}" -DRING_ADAPTIVE=0 -I$S/transport $S/transport/ring.c $S/test/ring_bench.c -o $O/bench_fixed >/tmp/T127.b1.log 2>&1 || { cat /tmp/T127.b1.log; exit 1; }
gcc "${CF[@]}" -I$S/transport $S/transport/ring.c $S/test/ring_bench.c -o $O/bench_adapt >/tmp/T127.b2.log 2>&1 || { cat /tmp/T127.b2.log; exit 1; }
timeout 3m $O/bench_fixed >/tmp/T127.fixed.log 2>&1 || { tail -20 /tmp/T127.fixed.log; exit 1; }
timeout 3m $O/bench_adapt >/tmp/T127.adapt.log 2>&1 || { tail -20 /tmp/T127.adapt.log; exit 1; }
echo fixed; grep RINGBENCH /tmp/T127.fixed.log; echo adaptive; grep RINGBENCH /tmp/T127.adapt.log
python3 -I - <<'PY'
import re
def rd(p):
    t=open(p).read()
    b=re.search(r'RINGBENCH burst p50_us=([\d.]+) p99_us=([\d.]+) cpu_ms=([\d.]+)',t); s=re.search(r'RINGBENCH sparse p50_us=([\d.]+) cpu_ms=([\d.]+)',t)
    assert b and s,('missing lines',p); return float(b.group(1)),float(s.group(2)),float(s.group(1))
fb,fs,_=rd('/tmp/T127.fixed.log'); ab,as_,_=rd('/tmp/T127.adapt.log')
print('burst p50 fixed=%.2f adapt=%.2f | sparse cpu fixed=%.1f adapt=%.1f'%(fb,ab,fs,as_))
assert fb>0 and fs>0
assert ab<=1.5*fb+2,'adaptive burst latency regressed'
assert as_<=0.5*fs,'adaptive sparse cpu not reduced'
PY
grep -q 'RING_ADAPTIVE' $S/transport/ring.c
echo PASS
