#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
P=$(ls patches/panvk-kbase/0002-*.patch 2>/dev/null | head -1 || true); [ -n "$P" ] || { echo "no 0002 patch"; exit 1; }
grep -q 'NEED_MMAP' "$P" && grep -q 'MEM_FREE' "$P" || { echo "patch lacks NEED_MMAP/MEM_FREE"; exit 1; }
grep -q '0002' patches/panvk-kbase/README.md || { echo "README missing 0002"; exit 1; }
for k in What Why Test Upstreamable; do sed -n '/0002/,$p' patches/panvk-kbase/README.md | grep -qi "$k" || { echo "README 0002 missing $k"; exit 1; }; done
F=build/panvk-kbase-src/src/src/panfrost/lib/kmod/kbase_kmod.c
grep -q 'NEED_MMAP' "$F" || { echo "patched source not found"; exit 1; }
SO=$(grep -oE 'BUILD=ok [^ ]+' orch/tasks/T363.md | tail -1 | cut -d' ' -f2 || true); [ -n "$SO" ] && [ -f "$SO" ] || { echo "no BUILD=ok .so"; exit 1; }
[ "$SO" -nt "$P" ] || { echo ".so older than patch"; exit 1; }
echo PASS
