#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
O=$(timeout 45m bash scripts/phone-settings-v2-test.sh 2>&1) || { tail -30 <<<"$O"; echo "test failed"; exit 1; }
for k in WELCOME_ONCE FLATPAK_TOGGLE_OK PKG_OPS_OK USER_RENAME_OK SUDO_PW_OK; do grep -q "^$k=1$" <<<"$O" || { echo "$k missing"; exit 1; }; done
[ -s docs/screens/T465-welcome.png ] || { echo "no screenshot"; exit 1; }
echo PASS
