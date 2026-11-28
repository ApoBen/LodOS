#!/bin/bash
set -e; set -o pipefail
cd /mnt/SSD/LodOS
S=scripts/phone-guest-panvk.sh
test -f "$S" || { echo "missing $S"; exit 1; }
bash -n "$S"
! grep -q 'TABLET_SERIAL' "$S" || { echo "uses tablet serial"; exit 1; }
! grep -qiE 'llvmpipe|lavapipe|swiftshader|softpipe' "$S" || { echo "sw renderer mentioned (D22)"; exit 1; }
for k in mali0 VK_ICD_FILENAMES vulkaninfo MESA_LOADER_DRIVER_OVERRIDE=zink --bench MALI0_OPEN_FAIL /opt/lodos-gpu/panvk; do
  grep -qF -- "$k" "$S" || { echo "script lacks: $k"; exit 1; }
done
O=$(ANDROID_SERIAL= DRY_RUN=1 timeout 60 bash "$S" 2>&1) || { tail -20 <<<"$O"; echo "dry run rc!=0"; exit 1; }
grep -qE '^PANVK_BUILD=build/panvk-(jim|kbase)-glibc' <<<"$O" || { echo "no PANVK_BUILD line"; tail -20 <<<"$O"; exit 1; }
if [ -s build/panvk-jim-glibc/libvulkan_panfrost.so ]; then grep -q '^PANVK_BUILD=build/panvk-jim-glibc' <<<"$O" || { echo "jim build exists but not chosen"; exit 1; }; fi
grep -qE '^\+ .*mali0' <<<"$O" || { echo "dry run shows no mali0 bind"; exit 1; }
grep -qE '^\+ .*vulkaninfo' <<<"$O" || { echo "dry run shows no vulkaninfo"; exit 1; }
O2=$(ANDROID_SERIAL= DRY_RUN=1 PANVK_BUILD=build/panvk-kbase-glibc timeout 60 bash "$S" 2>&1)
grep -q '^PANVK_BUILD=build/panvk-kbase-glibc' <<<"$O2" || { echo "override ignored"; exit 1; }
echo PASS
