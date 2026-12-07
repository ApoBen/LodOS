#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
bash scripts/fetch-box64-glibc.sh >/tmp/T412.fetch.log 2>&1 || { tail -20 /tmp/T412.fetch.log; echo "fetch failed"; exit 1; }
B=build/gamenative/box64-glibc/box64; S=build/gamenative/box64-glibc/SOURCE.txt
[ -s "$B" ] || { echo "no box64"; exit 1; }
H=$(readelf -h "$B"); grep -q <<<"$H" 'AArch64' || { echo "not aarch64"; exit 1; }
L=$(readelf -l "$B"); grep -q <<<"$L" 'ld-linux-aarch64.so.1' || { echo "not glibc interp (bionic?)"; exit 1; }
D=$(readelf -d "$B"); ! grep -qE 'libandroid|liblog\.so' <<<"$D" || { echo "android libs linked"; exit 1; }
grep -qE '^VERSION=[0-9]+\.[0-9]+' "$S" && grep -qE '^SHA256=[0-9a-f]{64}$' "$S" || { echo "SOURCE.txt incomplete"; exit 1; }
SHA=$(sed -n 's/^SHA256=//p' "$S"); U=$(sed -n 's/^URL=//p' "$S"); [ -n "$U" ] || { echo "no URL"; exit 1; }
grep -q '^## Box64 glibc (T412)' docs/research/gamenative-reuse.md || { echo "doc section missing"; exit 1; }
echo "BOX64=$(sed -n 's/^VERSION=//p' "$S")"; echo PASS
