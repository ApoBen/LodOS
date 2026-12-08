#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
test -x scripts/check-patches.sh || chmod +x scripts/check-patches.sh 2>/dev/null || true
out=$(bash scripts/check-patches.sh 2>&1) || { echo "$out"; echo "real repo fails"; exit 1; }
grep -q 'patches ok' <<<"$out" || { echo "$out"; exit 1; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
cp -r patches UPSTREAM.md "$T"/
mkdir -p "$T/patches/fakeproj"; echo 'diff --git a/x b/x' > "$T/patches/fakeproj/0001-x.patch"
if bash scripts/check-patches.sh "$T" >"$T/o1" 2>&1; then echo "undocumented patch not detected"; exit 1; fi
grep -q 'MISSING fakeproj' "$T/o1" || { cat "$T/o1"; exit 1; }
printf 'What: x\nWhy: y\nTest: z\nUpstreamable: no\n0001-x.patch\n' > "$T/patches/fakeproj/README.md"
echo "| fakeproj | candidate |" >> "$T/UPSTREAM.md"
bash scripts/check-patches.sh "$T" >"$T/o2" 2>&1 || { cat "$T/o2"; echo "documented patch rejected"; exit 1; }
echo 'diff' > "$T/patches/mesa/0099-new.patch"
if bash scripts/check-patches.sh "$T" >/dev/null 2>&1; then echo "unlisted patch basename not detected"; exit 1; fi
grep -q 'check-patches' GEMINI.md
echo PASS
