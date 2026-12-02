#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
S=$(sed -n '/^## T358 WSI shm choice/,/^## /p' docs/research/phone-zero-copy.md)
RC=$(grep -m1 -E '^ROOT_CAUSE=' <<<"$S") || { echo "no ROOT_CAUSE"; exit 1; }
grep -qiE 'not isolated|unknown|unclear|TODO' <<<"$RC" && { echo "vague root cause"; exit 1; }
P=$(sed -E 's/^ROOT_CAUSE=([^: ]+):([0-9]+).*/\1/' <<<"$RC"); L=$(sed -E 's/^ROOT_CAUSE=([^: ]+):([0-9]+).*/\2/' <<<"$RC")
[ -f "$P" ] || { echo "cited file missing: $P"; exit 1; }
[ "$L" -le "$(wc -l <"$P")" ] || { echo "cited line out of range"; exit 1; }
grep -qE '^FIX=.{20,}' <<<"$S" || { echo "no FIX"; exit 1; }
PT=$(ls patches/panvk-kbase/*wsi-dmabuf-no-drm*.patch | head -1) || { echo "no patch"; exit 1; }
grep -q "$(basename "$PT")" patches/panvk-kbase/README.md || { echo "README lacks patch"; exit 1; }
O=$(timeout 90m bash scripts/build-panvk-kbase-glibc.sh 2>&1) || { tail -30 <<<"$O"; echo "build failed"; exit 1; }
grep -qiE "$(basename "$PT" .patch)|wsi-dmabuf-no-drm" <<<"$O" || { tail -20 <<<"$O"; echo "build log does not show patch applied"; exit 1; }
echo PASS
