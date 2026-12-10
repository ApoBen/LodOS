#!/usr/bin/env bash
# Talk to local Qwen as an emergency coordinator (Claude limit full). Free, offline. Uses OpenCode (lighter than Claude Code).
# Usage: bash scripts/qwen-coord.sh            -> interactive chat
#        bash scripts/qwen-coord.sh "durum ne" -> one answer and exit
# While open: runner starts no new Qwen task and a running Qwen task is frozen (SIGSTOP), resumed on exit.
set -euo pipefail
R=/mnt/SSD/LodOS; S=$R/orch/state; cd "$R"
desc(){ local p; for p in $(pgrep -P "$1"); do echo "$p"; desc "$p"; done; }
FROZEN=""
for w in $(pgrep -f "qwen-opencode-impl.json" || true); do FROZEN="$FROZEN $w $(desc "$w")"; done
resume(){ [ -n "$FROZEN" ] && kill -CONT $FROZEN 2>/dev/null; rm -f "$S/qwen_chat"; }
touch "$S/qwen_chat"; trap resume EXIT
[ -n "$FROZEN" ] && { kill -STOP $FROZEN 2>/dev/null || true; echo "Qwen'in otomatik görevi ($(cat "$S/qwen_busy" 2>/dev/null)) sohbet boyunca donduruldu."; }
if ! curl -s -m 2 127.0.0.1:8089/health | grep -q ok; then
  echo "Qwen başlatılıyor (~1 dk)..."; systemctl --user start llama-qwen4
  for _ in $(seq 90); do curl -s -m 2 127.0.0.1:8089/health | grep -q ok && break; sleep 2; done
fi
echo "İlk cevap birkaç dakika sürebilir, sonrakiler daha hızlı."
export OPENCODE_CONFIG=$R/orch/qwen-opencode.json
if [ $# -gt 0 ]; then opencode run "$*" </dev/null; else opencode; fi
