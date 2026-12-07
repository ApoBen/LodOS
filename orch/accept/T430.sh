#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
S=scripts/phone-wine.sh
bash -n $S
grep -q -- '--stage-only' $S || { echo "no --stage-only"; exit 1; }
D=$PWD/build/T430-stage; rm -rf "$D"
O=$(timeout 30m bash $S --stage-only "$D" 2>&1) || { tail -30 <<<"$O"; echo "stage-only failed"; exit 1; }
tail -20 <<<"$O"
grep -qx 'STAGE_OK=1' <<<"$O" || { echo "STAGE_OK missing"; exit 1; }
grep -qx 'MISSING_LIBS=0' <<<"$O" || { echo "libs missing"; exit 1; }
K=$(sed -n 's/^KERNEL32=//p' <<<"$O" | head -1)
[[ -n "$K" && -f "$K" && "$K" == "$D"/* ]] || { echo "kernel32 not in staged tree: $K"; exit 1; }
B=$(find "$D" -type f -name box64 | head -1); [[ -n "$B" ]] && file "$B" | grep -q aarch64 || { echo "no aarch64 box64 in stage"; exit 1; }
grep -q '## T430 stage dry run' docs/research/gamenative-reuse.md || { echo "doc section missing"; exit 1; }
grep -qE '/mnt/SSD/games|Hades[^ ]*GOG' $S && { echo "literal user path (R99)"; exit 1; }
echo PASS
