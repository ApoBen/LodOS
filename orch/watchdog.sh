#!/usr/bin/env bash
# Unattended Haiku check every 45 min (user 12-10). Skips when Claude weekly use >= 80% cap or a check is still running.
R=/mnt/SSD/LodOS; S=$R/orch/state; L=$R/orch/logs; cd "$R" || exit 1
exec 7>"$S/watchdog.lock"; flock -n 7 || exit 0
[ -f "$R/orch/CLAUDE_OFF" ] && { echo "$(date '+%F %T') WATCHDOG skipped (CLAUDE_OFF)" >> "$L/runner.log"; exit 0; }
read -r u5 r5 u7 r7 < "$S/claude_util" 2>/dev/null
awk -v w="${u7:-0}" -v c="$(cat "$S/haiku_7d_cap" 2>/dev/null || echo 0.80)" 'BEGIN{exit !(w>=c)}' && { echo "$(date '+%F %T') WATCHDOG skipped (weekly ${u7})" >> "$L/runner.log"; exit 0; }
echo "$(date '+%F %T') WATCHDOG start" >> "$L/runner.log"
timeout 25m claude -p "$(cat "$R/orch/watchdog-prompt.md")" --model haiku --output-format json --dangerously-skip-permissions </dev/null > "$L/watchdog-$(date +%Y%m%d-%H%M).json" 2>&1
echo "$(date '+%F %T') WATCHDOG end rc=$?" >> "$L/runner.log"
