#!/bin/bash
# Short phone log for agents: only warnings/errors from LodOS, wine/box64 and crashes (keeps model context small).
# Usage: scripts/logcat-errors.sh [lines=80]   (env: ANDROID_SERIAL; add LOGCAT_GREP='extra|words' to widen)
# Needs: phone
set -o pipefail
adb logcat -d -v brief '*:W' 2>/dev/null \
  | grep -iE "lodos|wine|box64|steam|fatal|crash|AndroidRuntime|lowmemorykiller|SIGSEGV|${LOGCAT_GREP:-__none__}" \
  | awk '!seen[$0]++' | tail -n "${1:-80}"
