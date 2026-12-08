#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
p=$(ls patches/wlroots/0001-*.patch | head -1)
t=$(mktemp -d); cp -a build/wlroots-src/. "$t"/
( cd "$t" && patch -p1 --dry-run -s < "/mnt/SSD/LodOS/$p" ) || { echo "patch does not apply to pristine"; rm -rf "$t"; exit 1; }
rm -rf "$t"
grep -q 'LODOS_WLR_NODRM' "$p"
grep -qiE 'glReadPixels' "$p" || { echo "no pixel read-back in patch"; exit 1; }
grep -qiE 'surfaceless|platform_device' "$p" || { echo "no surfaceless egl"; exit 1; }
f=build/wlroots-nodrm/libwlroots-0.18.so
test -s "$f" || { echo "lib not built"; exit 1; }
grep -qa 'LODOS_WLR_NODRM' "$f" || { echo "lib lacks patch"; exit 1; }
grep -qiE 'upstream' patches/wlroots/README.md
grep -qi 'wlroots' UPSTREAM.md
echo PASS
