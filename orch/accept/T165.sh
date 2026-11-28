#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
[ -n "${TABLET_SERIAL:-}" ] || { echo "no TABLET_SERIAL"; exit 1; }
O=$(TABLET_SERIAL=$TABLET_SERIAL timeout 90m bash scripts/tablet-wlroots-build.sh 2>&1) || { tail -40 <<<"$O"; echo "build rc!=0"; exit 1; }
grep -E '^WLR_(LIB|EXPORTS)=' <<<"$O" || true
source scripts/tablet-guest-lib.sh
F=$(guest 'file -L /opt/wlr-lodos/lib/libwlroots-0.18.so; cat /opt/wlr-lodos/PATCH_SHA' 2>&1 | tr -d '\r'); echo "$F"
grep -q 'ARM aarch64' <<<"$F" || { echo "lib missing or not aarch64"; exit 1; }
sha=$(sha256sum patches/wlroots/0001-lodos-nodrm-gles2-shm-readback.patch | cut -c1-64)
grep -q "$sha" <<<"$F" || { echo "PATCH_SHA mismatch (stale build)"; exit 1; }
N=$(guest "nm -D --defined-only /opt/wlr-lodos/lib/libwlroots-0.18.so | grep -c ' T wlr_'" 2>&1 | tr -dc 0-9); echo "exports=$N"
[ "${N:-0}" -ge 300 ] || { echo "too few wlr_ exports"; exit 1; }
S=$(guest "strings /opt/wlr-lodos/lib/libwlroots-0.18.so | grep -c LODOS_WLR_NODRM" 2>&1 | tr -dc 0-9)
[ "${S:-0}" -ge 1 ] || { echo "patch not in lib"; exit 1; }
grep -q '## wlroots aarch64 (T165)' docs/research/turnip-tablet.md
echo PASS
