#!/bin/bash
set -e; cd "$(git rev-parse --show-toplevel)"
D=docs/research/gamenative-imagefs.md; [ -f $D ] || { echo "no $D"; exit 1; }
for k in URL LICENSE PROPRIETARY HOW_GN_INSTALLS; do grep -q "^$k=" $D || grep -q "$k=" $D || { echo "missing $k="; exit 1; }; done
U=$(grep -m1 -o 'URL=[^ ]*' $D | cut -d= -f2-)
if [ "$U" = none ]; then grep -q 'BUILD_RECIPE=' $D || { echo "URL=none needs BUILD_RECIPE"; exit 1; }; echo PASS; exit 0; fi
F=$(grep -m1 -o 'FILE=[^ ]*' $D | cut -d= -f2-); S=$(grep -m1 -o 'SHA256=[0-9a-f]*' $D | cut -d= -f2)
[ -s "$F" ] || { echo "archive $F missing"; exit 1; }
[ "$(sha256sum "$F" | cut -d' ' -f1)" = "$S" ] || { echo "sha mismatch"; exit 1; }
tar -tf "$F" 2>/dev/null | head -1 | grep -q . || { echo "not a readable tar"; exit 1; }
git ls-files | grep -q 'build/research/imagefs' && { echo "archive committed"; exit 1; }
echo PASS
