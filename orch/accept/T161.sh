#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
[ -n "${TABLET_SERIAL:-}" ] || { echo "no TABLET_SERIAL"; exit 1; }
grep -q -- '--bench' tools/glesprobe/glesprobe.c
O=$(BENCH=1 TABLET_SERIAL=$TABLET_SERIAL timeout 30m bash scripts/tablet-guest-zink.sh 2>&1) || { echo "$O" | tail -30; echo "script rc!=0"; exit 1; }
grep -E '^(RENDERER|BENCH) ' <<<"$O" || true
grep -qiE '^RENDERER .*zink.*(turnip|adreno|fd)' <<<"$O" || { echo "renderer not zink on Turnip"; exit 1; }
! grep -qiE 'llvmpipe|lavapipe|softpipe|swiftshader' <<<"$O" || { echo "sw renderer"; exit 1; }
B=$(grep -E '^BENCH frames=[0-9]+ ms=[0-9.]+ fps=[0-9.]+ mpix_s=[0-9.]+' <<<"$O" | tail -1)
[ -n "$B" ] || { echo "no BENCH line"; echo "$O" | tail -20; exit 1; }
fr=$(sed -E 's/.*frames=([0-9]+).*/\1/' <<<"$B"); mp=$(sed -E 's/.*mpix_s=([0-9]+).*/\1/' <<<"$B")
[ "$fr" -ge 300 ] && [ "$mp" -ge 100 ] || { echo "bench too small/slow: $B"; exit 1; }
grep -q '## GLES bench (T161)' docs/research/turnip-tablet.md
echo PASS
