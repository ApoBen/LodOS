#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
O=$(timeout 60m bash scripts/phone-flatpak-test.sh 2>&1) || { tail -30 <<<"$O"; echo "flatpak test failed"; exit 1; }
grep -E '^(FLATPAK|BAZAAR)_' <<<"$O"
for k in FLATPAK_RUN_OK BAZAAR_RUN_OK FLATPAK_UPDATE_OK; do grep -q "^$k=1$" <<<"$O" || { echo "$k missing"; exit 1; }; done
[ -s docs/screens/T462-bazaar.png ] && [ -s docs/research/flatpak-phone.md ] || { echo "missing proof"; exit 1; }
echo PASS
