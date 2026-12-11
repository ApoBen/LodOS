#!/usr/bin/env bash
# Checkpoint review (agy Hydrogen since 12-07). exit 0=ok, 2=claude usage limit (cooldown), 1=fail
R=/mnt/SSD/LodOS; O=$R/orch; S=$O/state; L=$O/logs
cd "$R" || exit 1
now=$(date +%s)
[ -f "$O/CLAUDE_OFF" ] && { echo "$(date '+%F %T') REVIEW skipped (CLAUDE_OFF, user 12-11)" >> "$L/runner.log"; exit 2; }
[ -s "$S/agy_only" ] && { echo "$(date '+%F %T') REVIEW skipped (agy reserved for video, user 12-11)" >> "$L/runner.log"; exit 2; }
if [ -f "$S/claude_limited_until" ] && [ "$now" -lt "$(cat "$S/claude_limited_until")" ]; then
  echo "$(date '+%F %T') REVIEW skipped (claude cooldown)" >> "$L/runner.log"; exit 2; fi
out="$L/review-$(date +%Y%m%d-%H%M%S).json"
echo "$(date '+%F %T') REVIEW start" >> "$L/runner.log"
# user 12-10: reviewer (task planner) = Claude Opus while orch/AGY_OFF exists (was Haiku) (only writes/queues task files, never implements)
if [ -f "$O/AGY_OFF" ]; then
  timeout 45m claude -p "$(cat "$O/review_prompt.md")
REVIEWER ONLY: do not implement or edit code; only update task files (orch/tasks), ai.md and queue new small, objective tasks (PC-only tasks get 'local: yes'). Never run git commands that move HEAD or stash." --model ${REVIEW_CLAUDE_MODEL:-opus} --output-format json --dangerously-skip-permissions </dev/null >"$out" 2>&1
else
  timeout 45m "$HOME/.gemini/bin/agy" -p "$(cat "$O/review_prompt.md")" --model ${REVIEW_MODEL:-gemini-4-hydrogen-high} --output-format json \
    --dangerously-skip-permissions --add-dir "$R" </dev/null >"$out" 2>&1
fi
if grep -qiE 'usage limit|limit reached|rate.?limit|out of (extra )?usage|resets? (at|in)' "$out" \
   && grep -q '"is_error": *true\|"is_error":true' "$out"; then
  echo $((now+3600)) > "$S/claude_limited_until"
  echo "$(date '+%F %T') REVIEW claude limit -> cooldown 1h" >> "$L/runner.log"; exit 2
fi
if grep -qE '"status": *"SUCCESS"|"is_error": *false' "$out"; then
  git add -A >/dev/null 2>&1; git commit -qm "review: checkpoint" >/dev/null 2>&1
  echo "$(date '+%F %T') REVIEW ok" >> "$L/runner.log"; exit 0; fi
echo "$(date '+%F %T') REVIEW failed (see $out)" >> "$L/runner.log"; exit 1
