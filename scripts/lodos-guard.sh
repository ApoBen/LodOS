#!/bin/bash
# Shared phone privacy guard (user 12-07/12-11), sourced by lodos-screencap.sh and lodos-screenrecord.sh.
# Needs ADB=(adb [-s serial]). check_windows: 0 = no notification on screen, no non-LodOS overlay. lodos_front: 0 = LodOS resumed + focused.
# Check window dump for heads-up/notification windows and non-org.lodos visible windows
# Allow system UI (com.android.systemui) and LodOS windows
check_windows() {
  local has_forbidden=0
  # user 12-11: only a notification actually ON SCREEN blocks (heads-up popup or open shade); records resting in the
  # closed shade don't. Fail closed: no SystemUI dump -> refuse.
  local sui
  sui=$("${ADB[@]}" shell dumpsys activity service com.android.systemui/.SystemUIService 2>/dev/null | tr -d '\r' || true)
  [[ -n "$sui" ]] || return 1
  if grep -qE 'isHeadsUpState\(\)=true|isPinned\(\)=true|headsupDisappearRunning=true|mExpandedVisible=true|panelExpanded: true|isPanelExpanded\(\)=true' <<<"$sui"; then
    has_forbidden=1
  fi
  # Visible windows from non-system, non-LodOS packages
  # Skip system packages (com.android.systemui, android, etc.) and LodOS
  local forbidden_packages
  forbidden_packages=$("${ADB[@]}" shell dumpsys window windows 2>/dev/null | \
    awk '/isOnScreen=true/{getline; getline; if(/package=/) {getline; if(/package=com.android.systemui/ || /package=android/ || /package=com.google.android/ || /package=org.lodos/) next; else {has_forbidden=1; print}}}' || true)
  [[ -n "$forbidden_packages" ]] && has_forbidden=1
  return $has_forbidden
}


lodos_front() {
  local top focus
  top=$("${ADB[@]}" shell dumpsys activity activities 2>/dev/null | grep -m1 -E 'topResumedActivity|mResumedActivity' || true)
  focus=$("${ADB[@]}" shell dumpsys window 2>/dev/null | grep -m1 'mCurrentFocus' || true)
  [[ "$top" == *org.lodos* && "$focus" == *org.lodos* ]]
}
