#!/usr/bin/env bash
# Talk to local Qwen as an emergency coordinator (Claude limit full). Free, offline.
# Usage: bash scripts/qwen-coord.sh            -> interactive chat
#        bash scripts/qwen-coord.sh "durum ne" -> one answer and exit
set -euo pipefail
R=/mnt/SSD/LodOS; S=$R/orch/state; cd "$R"
touch "$S/qwen_chat"; trap 'rm -f "$S/qwen_chat"' EXIT   # runner: no new qwen tasks, keeps server up
[ -s "$S/qwen_busy" ] && echo "Not: Qwen şu an $(cat "$S/qwen_busy") görevinde; cevaplar yavaş olabilir (görev bitene kadar)."
if ! curl -s -m 2 127.0.0.1:8089/health | grep -q ok; then
  echo "Qwen başlatılıyor (~1 dk)..."; systemctl --user start llama-qwen4
  for _ in $(seq 90); do curl -s -m 2 127.0.0.1:8089/health | grep -q ok && break; sleep 2; done
fi
P=$(cat "$R/orch/qwen-coord-prompt.md")
if [ $# -gt 0 ]; then
  "$R/orch/claudex-run.sh" claude_qwen -p "$*" --append-system-prompt "$P" --permission-mode acceptEdits \
    --allowedTools "Bash(bash orch/durum.sh*)" "Bash(tail *)" "Bash(grep *)" "Bash(sed -n *)" "Bash(ls *)" "Bash(cat *)" "Bash(git log *)" "Bash(git status*)" "Bash(git add *)" "Bash(git commit *)" "Bash(chmod +x orch/accept/*)" "Bash(bash -n orch/accept/*)" "Bash(bash orch/accept/*)" Read Write Edit
else
  "$R/orch/claudex-run.sh" claude_qwen --append-system-prompt "$P"
fi
