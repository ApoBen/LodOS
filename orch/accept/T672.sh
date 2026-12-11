#!/bin/bash
cd "$(git rev-parse --show-toplevel)" || exit 1
grep -q '^RESULT: ABOUT_GPU=1 ABOUT_DISK=1' orch/tasks/T672.md || { echo "no RESULT"; exit 1; }
[ -s docs/screens/T672-about.png ] || { echo "no shot"; exit 1; }
echo PASS
