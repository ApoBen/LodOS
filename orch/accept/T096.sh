#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
timeout 60m bash scripts/pc-build-wlroots-nodrm-guest.sh >/tmp/T096.log 2>&1 || { tail -30 /tmp/T096.log; exit 1; }
f=build/wlroots-nodrm/libwlroots-0.18.so
test -s "$f"; grep -qa 'LODOS_WLR_NODRM' "$f" || { echo "lib lacks patch"; exit 1; }
python3 -I -c "
import json;o={x['name']:x['value'] for x in json.load(open('build/wlroots-nodrm/meson-info/intro-buildoptions.json'))}
print(o['backends'],o['xwayland']); assert 'drm' in o['backends'] and 'libinput' in o['backends'], 'backends'; assert o['xwayland']=='enabled','xwayland'"
nm -D --undefined-only build/pc-rootfs/usr/bin/phoc | awk '{print $2}' | grep '^wlr_' | sort -u >/tmp/T096.need
nm -D --defined-only "$f" | awk '{print $3}' | sort -u >/tmp/T096.have
test -s /tmp/T096.need || { echo "no phoc imports read"; exit 1; }
miss=$(comm -23 /tmp/T096.need /tmp/T096.have); [ -z "$miss" ] || { echo "missing: $miss"; exit 1; }
! grep -q 'phoc-wlroots-abi' scripts/pc-phoc-gles.sh || { echo "stub shim still used"; exit 1; }
echo "need=$(wc -l </tmp/T096.need) all exported"
echo PASS
