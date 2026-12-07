#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
O=$(timeout 30m bash scripts/phone-sudo-test.sh 2>&1) || { tail -30 <<<"$O"; echo "sudo test failed"; exit 1; }
grep -E '^(SUDO_ID|APT_OK|HOSTNAME)=' <<<"$O"
grep -q '^SUDO_ID=0$' <<<"$O" || { echo "sudo not root"; exit 1; }
grep -q '^APT_OK=1$' <<<"$O" || { echo "apt install failed"; exit 1; }
grep -q '^HOSTNAME=lodos$' <<<"$O" || { echo "hostname not lodos"; exit 1; }
echo PASS
