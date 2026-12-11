#!/bin/bash
# Privacy guard (user 12-07): only capture the phone screen when LodOS is in front, never the user's own Android UI.
# usage: scripts/lodos-screencap.sh <out.png>   (exit 3 = refused, nothing written)
# shortcut: on-screen notifications detected via SystemUI dumpsys (heads-up/pinned/shade expanded) + non-org.lodos windows; waits up to 60 s.
set -euo pipefail
out=${1:?usage: $0 <out.png>}
ADB=(adb); [[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=(-s "$ANDROID_SERIAL")

source "$(dirname "${BASH_SOURCE[0]}")/lodos-guard.sh"

# wait (up to ~60 s) until no notification is on screen, then require 2 clean checks 2 s apart
ok=0
for i in $(seq 1 30); do
  if check_windows; then ok=$((ok+1)); [[ $ok -ge 2 ]] && break; else ok=0; fi
  sleep 2
done
if [[ $ok -lt 2 ]]; then
  rm -f "$out.tmp"
  echo "lodos-screencap: REFUSED, notification or non-LodOS overlay still on screen after 60 s" >&2; exit 3
fi

if ! lodos_front; then
  rm -f "$out.tmp"
  echo "lodos-screencap: REFUSED, LodOS not in front" >&2; exit 3
fi

"${ADB[@]}" exec-out screencap -p > "$out.tmp"
# a popup may have appeared during the capture: re-check, drop the image if so
check_windows || { rm -f "$out.tmp"; echo "lodos-screencap: REFUSED, notification appeared during capture" >&2; exit 3; }
mv "$out.tmp" "$out"
