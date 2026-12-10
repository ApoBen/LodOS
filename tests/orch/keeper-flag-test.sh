#!/usr/bin/env bash
# Purpose: Unit test for phone_work_active() in orch/phone/watch.sh using a temp state dir.
# Usage: bash tests/orch/keeper-flag-test.sh (no args; creates fake running-task files in a mktemp dir)
# Needs: pc
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
source "$ROOT/orch/phone/watch.sh"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/orch/state/running" "$TMP/orch/tasks"

flag(){ phone_work_active "$TMP" && echo 1 || echo 0; }

# 1. Idle: no running tasks
WORK_IDLE=$(flag)
echo "WORK_IDLE=$WORK_IDLE"
[ "$WORK_IDLE" = 0 ]

# 2. Only PC task running (needs_phone: no)
cat > "$TMP/orch/tasks/T900.md" <<'EOF'
---
id: T900
needs_phone: no
---
EOF
: > "$TMP/orch/state/running/T900"
WORK_PC=$(flag)
echo "WORK_PC=$WORK_PC"
[ "$WORK_PC" = 0 ]

# 3. Phone task running (needs_phone: yes)
cat > "$TMP/orch/tasks/T901.md" <<'EOF'
---
id: T901
needs_phone: yes
---
EOF
: > "$TMP/orch/state/running/T901"
WORK_PHONE=$(flag)
echo "WORK_PHONE=$WORK_PHONE"
[ "$WORK_PHONE" = 1 ]
