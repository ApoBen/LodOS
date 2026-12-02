#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
for p in nautilus gnome-console epiphany-browser; do grep -qE "^PKGS=.*\b$p\b" scripts/pc-guest.sh || { echo "PKGS lacks $p"; exit 1; }; done
grep -q '^## Applied (T331)' docs/research/app-startup-pc.md || { echo "no Applied section"; exit 1; }
timeout 40m bash scripts/pc-guest.sh setup >/tmp/T331-setup.log 2>&1 || { tail -30 /tmp/T331-setup.log; echo "setup fail"; exit 1; }
O=$(timeout 60m bash scripts/pc-app-matrix.sh 2>&1) || { tail -40 <<<"$O"; echo "matrix rc!=0"; exit 1; }
grep -E '^APP=' <<<"$O"
[ $(grep -cP '^APP=' <<<"$O") -ge 7 ] || { echo "need 7 apps"; exit 1; }
! grep -qP '^APP=\S+ STATUS=(MISSING|CRASH|NO_WINDOW)' <<<"$O" || { echo "not all apps OK"; exit 1; }
echo PASS
