#!/bin/bash
cd "$(git rev-parse --show-toplevel)" || exit 1
grep -q '^RESULT: MIC_IDLE_OFF=1 MIC_ON_DEMAND=1 MIC_SETTING_OFF=1' orch/tasks/T664.md || { echo "no RESULT"; exit 1; }
echo PASS
