#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
for a in firefox-esr libreoffice file-roller; do grep -q "$a" scripts/pc-app-matrix.sh || { echo "matrix lacks $a"; exit 1; }; done
O=$(APP_UID=1000 timeout 40m bash scripts/pc-app-matrix.sh 2>&1) || { tail -40 <<<"$O"; echo "matrix rc!=0"; exit 1; }
grep -E '^APP=' <<<"$O"
grep -qE '^APP=firefox(-esr)? STATUS=OK' <<<"$O" || { echo "firefox not OK"; exit 1; }
grep -qE '^APP=libreoffice\S* STATUS=OK' <<<"$O" || { echo "libreoffice not OK"; exit 1; }
ok=$(grep -cE '^APP=\S+ STATUS=OK' <<<"$O" || true); [ "$ok" -ge 10 ] || { echo "only $ok apps OK"; exit 1; }
grep -q '^## Basic apps (T350)' docs/research/app-startup-pc.md || { echo "doc section missing"; exit 1; }
grep -qE '^BASIC: APP=firefox' docs/research/app-startup-pc.md || { echo "no BASIC lines"; exit 1; }
echo PASS
