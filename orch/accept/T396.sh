#!/bin/bash
set -e; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
S=$(sed -n '/^## Scroll profile T396/,/^## [^S]/p' docs/research/phone-zero-copy.md)
[ -n "$S" ] || { echo "no section"; exit 1; }
for k in CLIENT_MS PHOC_MS LODOSWL_MS A_FPS B_FPS; do grep -qE "^$k=[0-9.]+" <<<"$S" || { echo "missing/non-numeric $k"; exit 1; }; done
grep -qE '^C_FPS=([0-9.]+|NA)' <<<"$S" || { echo "missing C_FPS"; exit 1; }
grep -qE '^SHM_FORMAT=(Argb8888|Xrgb8888|Abgr8888|Xbgr8888)' <<<"$S" || { echo "SHM_FORMAT"; exit 1; }
grep -qE '^TOP_THREAD=[^ ]+:[0-9.]+' <<<"$S" || { echo "TOP_THREAD"; exit 1; }
grep -qE '^BOTTLENECK=(client|phoc|lodos-wl|proot|pacing) .{20,}' <<<"$S" || { echo "BOTTLENECK missing/vague"; exit 1; }
ls scripts/phone-scroll-profile.sh scripts/phone-app-scroll.sh >/dev/null 2>&1 || grep -q PROFILE scripts/phone-app-scroll.sh || { echo "no profile script"; exit 1; }
echo PASS
