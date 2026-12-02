#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
S=scripts/proot-fastfstat-check.sh
[ -f $S ] || { echo "no script"; exit 1; }
O=$(timeout 20m bash $S 2>&1) || { tail -20 <<<"$O"; echo "script rc!=0"; exit 1; }
for k in L2S_VISIBLE_OFF L2S_VISIBLE_ON UID_ON GTK_IMPORT_MS_OFF GTK_IMPORT_MS_ON; do
  grep -qP "^$k=\d+" <<<"$O" || { echo "missing $k"; tail -20 <<<"$O"; exit 1; }
done
grep -P '^(L2S|UID|GTK)' <<<"$O"
off=$(grep -oP '^L2S_VISIBLE_OFF=\K\d+' <<<"$O"); [ "$off" = 0 ] || { echo "default mode shows l2s files?"; exit 1; }
V=$(grep -oP '^VERDICT: \K(SAFE_FOR_SESSION|UNSAFE_GETDENTS)$' <<<"$O") || { echo "no VERDICT"; exit 1; }
grep -q "Session check (T337)" patches/proot/README.md || { echo "README lacks T337 section"; exit 1; }
grep -q "$V" patches/proot/README.md || { echo "README lacks verdict value"; exit 1; }
echo "VERDICT $V"; echo PASS
