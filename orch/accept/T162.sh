#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
[ -n "${TABLET_SERIAL:-}" ] || { echo "no TABLET_SERIAL"; exit 1; }
O=$(TABLET_SERIAL=$TABLET_SERIAL timeout 40m bash scripts/tablet-glmark2.sh 2>&1) || { echo "$O" | tail -30; echo "script rc!=0"; exit 1; }
grep -E 'GL_RENDERER|GL_VERSION|glmark2 Score' <<<"$O" || true
grep -qiE 'GL_RENDERER: *.*zink.*(turnip|adreno|fd)' <<<"$O" || { echo "renderer not zink on Turnip"; echo "$O" | tail -20; exit 1; }
! grep -qiE 'llvmpipe|lavapipe|softpipe|swiftshader' <<<"$O" || { echo "sw renderer"; exit 1; }
S=$(grep -oE 'glmark2 Score: *[0-9]+' <<<"$O" | tail -1 | grep -oE '[0-9]+$')
[ -n "$S" ] && [ "$S" -ge 50 ] || { echo "no/low score: ${S:-none}"; echo "$O" | tail -20; exit 1; }
grep -q '## glmark2 (T162)' docs/research/turnip-tablet.md
echo "PASS score=$S"
