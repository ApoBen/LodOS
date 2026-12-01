#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
H=scripts/wlr-ahb-inject.sh
[ -x $H ] || { echo "no executable $H"; exit 1; }
for s in scripts/pc-build-wlroots-nodrm-guest.sh scripts/phone-wlroots-build.sh scripts/t?blet-wlroots-build.sh; do
  bash -n $s; grep -q 'wlr-ahb-inject.sh' $s || { echo "$s does not call inject"; exit 1; }
done
[ -f build/wlroots-src/render/meson.build ] || { echo "build/wlroots-src missing"; exit 1; }
W=$(mktemp -d); trap 'rm -rf $W' EXIT
cp -r build/wlroots-src/render build/wlroots-src/meson.build $W/ 2>/dev/null || cp -r build/wlroots-src/render $W/
O=$(md5sum build/wlroots-src/render/meson.build)
bash $H $W; S1=$(md5sum $W/render/meson.build | cut -d' ' -f1)
bash $H $W; S2=$(md5sum $W/render/meson.build | cut -d' ' -f1)
[ "$S1" = "$S2" ] || { echo "not idempotent"; exit 1; }
[ "$(grep -c '# lodos-ahb' $W/render/meson.build)" -ge 1 ] || { echo "no marker"; exit 1; }
for f in lodos_ahb.c lodos_ahb.h wsi_ahb_swap.c ahb_wsi_client.c ahb_wsi_proto.c ahb_wsi_select.c; do
  [ -f $W/render/lodos_ahb/$f ] || { echo "missing injected $f"; exit 1; }
  grep -q "$f" $W/render/meson.build || [ "${f##*.}" = h ] || { echo "$f not in meson.build"; exit 1; }
done
[ "$O" = "$(md5sum build/wlroots-src/render/meson.build)" ] || { echo "pristine build/wlroots-src modified"; exit 1; }
E=$(mktemp -d); bash $H $E/none >/dev/null 2>&1 && { echo "should fail on missing dir"; exit 1; }; rm -rf $E
grep -q 'wlr-ahb-inject' patches/wlroots/README.md && grep -qi 'upstreamable' patches/wlroots/README.md || { echo "README section missing"; exit 1; }
bash orch/accept/T265.sh >/dev/null || { echo "T265 regressed"; exit 1; }
echo PASS
