#!/bin/bash
cd "$(git rev-parse --show-toplevel)" || exit 1
grep -q '^RESULT: ASCII_LOGO=1' orch/tasks/T673.md || { echo "no RESULT"; exit 1; }
[ -s artwork/fastfetch/lodos-L.txt ] && [ -s docs/screens/T673-logo.png ] && grep -q lodos-L android/app/src/main/java/org/lodos/app/session/GuestSessionService.kt || exit 1
echo PASS
