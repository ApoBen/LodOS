#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
P=$(ls patches/tawc/0004-*.patch 2>/dev/null | head -1); [ -s "$P" ] || { echo "no 0004 patch"; exit 1; }
grep -q "$(basename "$P")" scripts/build-tawcroot.sh || grep -q '0004' scripts/build-tawcroot.sh || grep -q 'patches/tawc/\*' scripts/build-tawcroot.sh || { echo "build script does not apply 0004"; exit 1; }
grep -q '0004' patches/tawc/README.md || { echo "README lacks 0004"; exit 1; }
S=$(sed -n '/^## T368 tawcroot epiphany/,/^## T[0-9]/p' docs/research/app-startup-pc.md)
grep -qE '^ROOT_CAUSE=.{20,}' <<<"$S" || { echo "no ROOT_CAUSE"; exit 1; }
grep -qiE '^ROOT_CAUSE=.*(not (found|isolated)|unknown)' <<<"$S" && { echo "vague root cause"; exit 1; }
ARCH=x86_64 bash scripts/build-tawcroot.sh >/tmp/T368.build.log 2>&1 || { tail -20 /tmp/T368.build.log; echo "build fail"; exit 1; }
O=$(PC_APP_MATRIX_RUNNER=tawcroot APP_UID=1000 timeout 30m bash scripts/pc-app-matrix.sh 2>&1) || true
grep -E 'APP=epiphany' <<<"$O" | head -3
grep -qE 'APP=epiphany.*STATUS=OK|STATUS=OK.*APP=epiphany' <<<"$O" || { echo "epiphany still not OK under tawcroot"; tail -20 <<<"$O"; exit 1; }
N=$(grep -cE 'STATUS=OK' <<<"$O" || true); [ "$N" -ge 11 ] || { echo "only $N OK rows"; exit 1; }
echo PASS
