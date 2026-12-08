#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
f="docs/research/steam-assets-license.md"
test -s "$f"
for k in steam_api.dll steam_api64.dll GalaxyCommunication.exe experimental-drm; do
    grep -qE "^VERDICT .*${k}.* gpl3_compat=(yes|no) redistribute=(yes|no)" "$f" || { echo "missing VERDICT for $k"; exit 1; }
done
grep -qiE "gbe_fork|goldberg" THIRD_PARTY.md
python3 -I tools/license-audit.py . | grep -qE '^SUMMARY files=[0-9]+ .* incompat=0$'
python3 -I tools/check-doc-links.py . >/dev/null
echo PASS
