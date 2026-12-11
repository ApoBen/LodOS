#!/bin/bash
cd "$(git rev-parse --show-toplevel)" || exit 1
grep -q '^RESULT: SHOOTER=1 SCENES_TESTED=launch,grid,console' orch/tasks/T669.md || { echo "no RESULT"; exit 1; }
bash -n scripts/demo-shoot.sh || exit 1
l=$(bash scripts/demo-shoot.sh --list) || exit 1
for s in launch grid console files kicad photocraft filmcraft bazaar game; do grep -qw "$s" <<<"$l" || { echo "missing scene $s"; exit 1; }; done
grep -q 'lodos-screenrecord.sh' scripts/demo-shoot.sh && ! grep -qE 'screenrecord --|exec-out screencap' scripts/demo-shoot.sh || { echo "must record only via lodos-screenrecord.sh"; exit 1; }
grep -q 'user_rotation' scripts/demo-shoot.sh && grep -q trap scripts/demo-shoot.sh || { echo "rotation restore missing"; exit 1; }
echo PASS
