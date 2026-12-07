#!/bin/bash
# Privacy guard (user 12-07): only capture the phone screen when LodOS is in front, never the user's own Android UI.
# usage: scripts/lodos-screencap.sh <out.png>   (exit 3 = refused, nothing written)
# shortcut: a heads-up notification drawn over LodOS is not detected; upgrade if one ever leaks (crop/compare top band).
set -euo pipefail
out=${1:?usage: $0 <out.png>}
ADB=(adb); [[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=(-s "$ANDROID_SERIAL")
top=$("${ADB[@]}" shell dumpsys activity activities 2>/dev/null | grep -m1 -E 'topResumedActivity|mResumedActivity' || true)
focus=$("${ADB[@]}" shell dumpsys window 2>/dev/null | grep -m1 'mCurrentFocus' || true)
if [[ "$top" != *org.lodos* ]] || [[ "$focus" != *org.lodos* ]]; then
  echo "lodos-screencap: REFUSED, LodOS not in front (top='${top##* }' focus='${focus##* }')" >&2; exit 3
fi
"${ADB[@]}" exec-out screencap -p > "$out.tmp" && mv "$out.tmp" "$out"
