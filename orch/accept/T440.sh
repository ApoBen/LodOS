#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
O=$(timeout 30m bash scripts/phone-winlator.sh 2>&1) || { tail -30 <<<"$O"; echo "script failed"; exit 1; }
tail -8 <<<"$O"
grep -qx 'WINE_WINDOW=1' <<<"$O" || { echo "no wine window"; exit 1; }
grep -qE '^WINE_VER=[0-9]' <<<"$O" || { echo "no WINE_VER"; exit 1; }
P=docs/screens/T440-winecfg.png; [ -s $P ] || { echo "no screenshot"; exit 1; }
python3 - "$P" <<'PY'
import sys,zlib,struct
d=open(sys.argv[1],'rb').read(); assert d[:8]==b'\x89PNG\r\n\x1a\n'
# crude non-uniform check: compressed IDAT size vs pixel count
idat=b''.join(d[i+8:i+8+struct.unpack('>I',d[i:i+4])[0]] for i in range(8,len(d)) if d[i+4:i+8]==b'IDAT')
print('idat',len(idat)); assert len(idat)>20000, 'screenshot looks blank'
PY
echo PASS
