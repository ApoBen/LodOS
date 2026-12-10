#!/bin/bash
cd "$(git rev-parse --show-toplevel)"
r=$(grep -oP '^RESULT: WORKSHOP_ITEMS=\K[0-9]+ MODS_MENU_LISTED=[0-9]+' orch/tasks/T619.md) || { echo "no RESULT"; exit 1; }
set -- ${r/MODS_MENU_LISTED=/}; [ "$1" -ge 1 ] && [ "$2" -ge 1 ] || { echo "workshop not working: $r"; exit 1; }
[ -s docs/screens/T619-dst-workshop.png ] || { echo "no screenshot"; exit 1; }
echo PASS
