#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
O=$(timeout 20m bash scripts/phone-desktop-check.sh 2>&1) || { tail -30 <<<"$O"; echo "script failed"; exit 1; }
tail -6 <<<"$O"
grep -qx 'DESKTOP_FRAME=1' <<<"$O" || { echo "desktop still black"; exit 1; }
r=$(grep -oP '^PHOC_RSS_MB=\K[0-9]+' <<<"$O"); g=$(grep -oP '^PHOC_RSS_GROWTH_MB=\K-?[0-9]+' <<<"$O")
[ -n "$r" ] && [ "$r" -lt 600 ] || { echo "phoc RSS ${r}MB >= 600"; exit 1; }
[ -n "$g" ] && [ "$g" -lt 50 ] || { echo "phoc grows ${g}MB/min"; exit 1; }
[ -s docs/screens/T446-desktop.png ] || { echo "no screenshot"; exit 1; }
echo PASS
