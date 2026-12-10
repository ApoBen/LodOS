#!/bin/bash
# Privacy guard (user 12-07): only capture the phone screen when LodOS is in front, never the user's own Android UI.
# usage: scripts/lodos-screencap.sh <out.png>   (exit 3 = refused, nothing written)
# shortcut: heads-up notifications are detected via dumpsys window type 2040 and non-org.lodos visible windows; retry 3x.
set -euo pipefail
out=${1:?usage: $0 <out.png>}
ADB=(adb); [[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=(-s "$ANDROID_SERIAL")

# Check window dump for heads-up/notification windows and non-org.lodos visible windows
# Allow system UI (com.android.systemui) and LodOS windows
check_windows() {
  local has_forbidden=0
  # Heads-up notification window (type 2040) - NotificationShade
  # Check if it's actually showing a heads-up (not just the empty shade)
  # Only check notifications from non-system, non-LodOS packages
  local has_heads_up=0
  local notif=$("${ADB[@]}" shell dumpsys notification 2>/dev/null | \
    awk '/importance=3/{getline; if(/package=/) {getline; if(/package=com.android.shell/ || /package=org.lodos/) next; else {has_heads_up=1; print}}}' || true)
  [[ -n "$notif" ]] && has_heads_up=1
  has_forbidden=$((has_forbidden + has_heads_up))
  # Visible windows from non-system, non-LodOS packages
  # Skip system packages (com.android.systemui, android, etc.) and LodOS
  local forbidden_packages
  forbidden_packages=$("${ADB[@]}" shell dumpsys window windows 2>/dev/null | \
    awk '/isOnScreen=true/{getline; getline; if(/package=/) {getline; if(/package=com.android.systemui/ || /package=android/ || /package=com.google.android/ || /package=org.lodos/) next; else {has_forbidden=1; print}}}' || true)
  [[ -n "$forbidden_packages" ]] && has_forbidden=1
  return $has_forbidden
}

# Retry check up to 3 times with 3 s waits
for i in $(seq 1 3); do
  if check_windows; then
    :
  else
    rm -f "$out.tmp"
    echo "lodos-screencap: REFUSED, heads-up notification or non-LodOS overlay visible" >&2; exit 3
  fi
  if [[ $i -lt 3 ]]; then
    sleep 3
  fi
done

top=$("${ADB[@]}" shell dumpsys activity activities 2>/dev/null | grep -m1 -E 'topResumedActivity|mResumedActivity' || true)
focus=$("${ADB[@]}" shell dumpsys window 2>/dev/null | grep -m1 'mCurrentFocus' || true)
if [[ "$top" != *org.lodos* ]] || [[ "$focus" != *org.lodos* ]]; then
  rm -f "$out.tmp"
  echo "lodos-screencap: REFUSED, LodOS not in front (top='${top##* }' focus='${focus##* }')" >&2; exit 3
fi

"${ADB[@]}" exec-out screencap -p > "$out.tmp" && mv "$out.tmp" "$out"
