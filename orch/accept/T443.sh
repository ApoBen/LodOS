#!/bin/bash
set -e; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
D=docs/research/gamenative-wcp.md; [ -f $D ] || { echo "no $D"; exit 1; }
for k in WINE_URL WINE_FILE WINE_SHA256 LICENSE PROPRIETARY DEFAULT_SRC HOW_GN_INSTALLS; do grep -q "$k=" $D || { echo "missing $k="; exit 1; }; done
F=$(grep -m1 -o 'WINE_FILE=[^ ]*' $D | cut -d= -f2-); S=$(grep -m1 -o 'WINE_SHA256=[0-9a-f]*' $D | cut -d= -f2)
[ -s "$F" ] || { echo "wine archive $F missing"; exit 1; }
[ "$(sha256sum "$F" | cut -d' ' -f1)" = "$S" ] || { echo "sha mismatch"; exit 1; }
L=$(tar -tf "$F" 2>/dev/null || true)
grep -qE '(^|/)bin/wine(64)?$|(^|/)wine(64)?$' <<<"$L" || { echo "no wine binary in archive listing"; exit 1; }
grep -qE 'arm64ec|aarch64-windows|arm64-windows' <<<"$L" || echo "WARN: no arm64ec dir seen"
git ls-files | grep -q 'build/research/wcp' && { echo "archive committed"; exit 1; }
echo PASS
