#!/bin/bash
# Codex quota reserve (user 12-02): free plan = MONTHLY window. Without phone, stop Codex at PC cap so
# phone work keeps budget; with phone connected allow up to PHONE cap. Runs from a systemd --user timer.
# Caps: orch/state/codex_caps = "<pc_cap> <phone_cap>" (used_percent). Only removes CODEX_OFF it created.
O=/mnt/SSD/LodOS/orch; S=$O/state; M=$S/codex_reserve_off
read -r PC PH < "$S/codex_caps" 2>/dev/null || { PC=12; PH=20; }
# newest session that actually carries rate_limits (a just-started one may have none yet)
u=""; for f in $(ls -t $(find "$HOME/.codex/sessions" -name '*.jsonl' -mmin -1440 2>/dev/null) 2>/dev/null); do
  u=$(grep -o '"primary":{"used_percent":[0-9.]*' "$f" 2>/dev/null | tail -1 | grep -o '[0-9.]*$'); [ -n "$u" ] && break; done
[ -n "$u" ] || exit 0
set -a; . "$O/local/env" 2>/dev/null; set +a
cap=$PC; adb -s "$ANDROID_SERIAL" get-state >/dev/null 2>&1 && cap=$PH
if python3 -c "import sys; sys.exit(0 if float('$u') >= float('$cap') else 1)"; then
  [ -f "$O/CODEX_OFF" ] || { touch "$O/CODEX_OFF" "$M"; echo "$(date '+%F %T') CODEX reserve: used=$u >= cap=$cap -> CODEX_OFF" >> "$O/logs/runner.log"; }
elif [ -f "$M" ]; then
  rm -f "$O/CODEX_OFF" "$M"; echo "$(date '+%F %T') CODEX reserve: used=$u < cap=$cap -> codex back" >> "$O/logs/runner.log"
fi
