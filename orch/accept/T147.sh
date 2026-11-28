#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
O=$(timeout 15m bash scripts/pc-desktop.sh osk 2>&1) || { echo "$O" | tail -40; echo "pc-desktop osk rc!=0"; exit 1; }
grep -E '^OSK ' <<<"$O"
grep -qE '^OSK squeekboard pid=[0-9]+' <<<"$O" || { echo "squeekboard not running"; exit 1; }
d=$(sed -n 's/^OSK diff_bottom=\([0-9.]*\).*/\1/p' <<<"$O" | tail -1)
python3 -I -c "import sys; sys.exit(0 if float(sys.argv[1])>=0.10 else 1)" "${d:-0}" || { echo "OSK not visible (diff_bottom=$d)"; exit 1; }
for p in docs/screens/T147-osk.png docs/screens/T147-osk-tr.png; do [ -s "$p" ] || { echo "missing $p"; exit 1; }; done
python3 -I -c "import sys,zlib; d=open(sys.argv[1],'rb').read(); assert d[:8]==b'\x89PNG\r\n\x1a\n'" docs/screens/T147-osk.png
grep -q '^OSK tr ok' <<<"$O" || echo "WARN: tr layout not confirmed"
grep -q '^## T147 squeekboard PC' docs/research/keyboard.md
sleep 2; ! pgrep -f 'squeekboar[d]|/usr/bin/pho[c]' >/dev/null || { echo "session left running"; exit 1; }
echo PASS
