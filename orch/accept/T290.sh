#!/bin/bash
set -e
cd "$(git rev-parse --show-toplevel)"
p=patches/wine/0001-android-anon-copy-image-sections.patch
[ -s $p ] || { echo "no patch"; exit 1; }
grep -q LODOS_WINE_ANON_IMAGE $p
r=patches/wine/README.md
for h in What Why Test Upstreamable; do grep -qiE "^#+ .*$h" $r || { echo "README missing $h"; exit 1; }; done
grep -q wine UPSTREAM.md
w=third_party/src/hangover/wine
[ -f $w/dlls/ntdll/unix/virtual.c ] || { echo "no wine src"; exit 1; }
git -C $w apply --check "$PWD/$p"
echo PASS
