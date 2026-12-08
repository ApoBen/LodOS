#!/bin/bash
# Fail a phone task if org.lodos.app logged a crash or a repeating error since $1 (epoch secs).
# User 12-03: a JNI "No implementation found" error spammed 10x/s unnoticed for 10 min.
# Usage: logcat-check.sh <since_epoch> [repeat_threshold=30]
set -o pipefail; export LC_ALL=C
since=$1; thr=${2:-30}
uid=$(adb shell cmd package list packages -U org.lodos.app 2>/dev/null | grep -oE 'uid:[0-9]+' | head -1 | cut -d: -f2)
[ -n "$uid" ] || { echo "LOGCAT_CHECK=skip (app uid unknown)"; exit 0; }
L=$(adb logcat -d -v epoch --uid="$uid" '*:E' 2>/dev/null | awk -v s="$since" '$1+0 >= s' \
  | grep -v 'TurboSchedMonitor: failed to find setSchedAffinity method')   # HyperOS framework noise logged under our uid, not app code
crash=$(grep -E 'FATAL EXCEPTION|Fatal signal [0-9]+' <<<"$L" | head -3)
# normalize: drop time/pid/tid, collapse numbers/hex so the same error with varying values groups together
rep=$(sed -E 's/^[^A-Z]* [EF] //; s/0x[0-9a-fA-F]+/#/g; s/[0-9]+/#/g' <<<"$L" \
  | sort | uniq -c | sort -rn | awk -v t="$thr" '$1>=t' | head -5)
if [ -n "$crash" ] || [ -n "$rep" ]; then
  echo "LOGCAT_CHECK=FAIL (org.lodos.app since $(date -d @"$since" +%H:%M:%S), repeat>=$thr or crash)"
  [ -n "$crash" ] && echo "CRASH: $crash"
  [ -n "$rep" ] && echo "REPEATING ERRORS (count message):" && cut -c1-220 <<<"$rep"
  echo "Fix the root cause; do not silence or catch the error to pass this check."
  exit 1
fi
echo "LOGCAT_CHECK=ok"
