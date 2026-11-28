#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
bash tools/glesprobe/build.sh >/tmp/T136.build.log 2>&1 || { tail -20 /tmp/T136.build.log; exit 1; }
O=$(EGL_PLATFORM=surfaceless MESA_LOADER_DRIVER_OVERRIDE=zink timeout 60 tools/glesprobe/glesprobe 2>&1) || { echo "$O" | tail -20; echo "probe rc!=0"; exit 1; }
echo "$O" | tail -20
grep -qi '^RENDERER .*zink' <<<"$O" || { echo "not zink"; exit 1; }
for c in rgba_linear rgba_mipdefault bgra_linear bgra_rowlength bgra_subimage rgbx_shader; do
  grep -q "^CASE $c center=" <<<"$O" || { echo "missing case $c"; exit 1; }
done
grep -q '^CASE rgba_linear center=255,0,0,255' <<<"$O" || { echo "rgba control not red"; exit 1; }
test -s docs/research/T097-zink-texture.md
grep -q 'CASE bgra_linear' docs/research/T097-zink-texture.md || { echo "doc lacks real case lines"; exit 1; }
echo PASS
