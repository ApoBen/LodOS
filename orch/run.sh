#!/usr/bin/env bash
# LodOS autonomous runner. Zero-AI-cost loop: dispatch tasks to agy, verify, commit, ask Claude to review at checkpoints.
set -u
R=/mnt/SSD/LodOS; O=$R/orch; T=$O/tasks; S=$O/state; L=$O/logs
AGY=$HOME/.gemini/bin/agy
PHONE=${ANDROID_SERIAL:-}
REVIEW_EVERY=${REVIEW_EVERY:-10}   # user 12-03: Claude weekly 50% -> fewer reviews
mkdir -p "$S" "$L"
exec 9>"$S/lock"; flock -n 9 || [ -s "$S/lanes.adopt" ] || { echo "runner already running"; exit 0; }   # shortcut: after a hot restart, old lanes may still hold the lock; lock is free again once they end
cd "$R" || exit 1
[ -f "$O/env.sh" ] && source "$O/env.sh"

log(){ echo "$(date '+%F %T') $*" | tee -a "$L/runner.log"; }
field(){ sed -n "s/^$2: *//p" "$1" | head -1; }
setf(){ sed -i "0,/^$2:.*/s//$2: $3/" "$1"; }
# local Android emulator (AVD "lodos", x86_64 + ARM translation): app UI/Steam tests only (proot ptrace hangs under translation)
emu_start(){ pgrep -f -- '-avd lodos' >/dev/null || systemd-run --user --collect --unit=lodos-emulator -q -p CPUWeight=20 -p IOWeight=20 -p CPUQuota=300% -p MemoryHigh=3G -E ANDROID_HOME="$ANDROID_HOME" -E ANDROID_SDK_ROOT="$ANDROID_HOME" "$ANDROID_HOME/emulator/emulator" -avd lodos -no-window -no-audio -no-boot-anim -gpu swiftshader_indirect -no-snapshot-save -port 5554 >"$L/emulator.log" 2>&1 </dev/null & }
emu_ok(){ [ ! -f "$O/EMU_OFF" ] || return 1; [ "$(adb -s emulator-5554 shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ] && return 0; emu_start; return 1; }
phone_ok(){ [ ! -f "$O/PHONE_OFF" ] && adb get-state 2>/dev/null | grep -q device; }
tablet_ok(){ [ -n "${TABLET_SERIAL:-}" ] && adb -s "$TABLET_SERIAL" get-state 2>/dev/null | grep -q device; }
checklist(){ bash "$O/checklist.sh" >/dev/null 2>&1; }
commit(){ ( flock 8; git symbolic-ref -q HEAD >/dev/null || { log "ALERT detached HEAD before commit ($1): not committing, PAUSE set"; touch "$O/PAUSE"; notify-send -u critical -a LodOS "LodOS: git HEAD ayrıldı" "Runner durduruldu, koordinatöre haber ver" 2>/dev/null; exit 0; }; git add -A >/dev/null 2>&1; local o; o=$(git commit -qm "$1" 2>&1) || { echo "$o" | grep -q 'pre-commit' && { log "COMMIT BLOCKED ($1): $(echo "$o" | head -2 | tr '\n' ' ')"; notify-send -u critical -a LodOS "LodOS: commit engellendi" "Kişisel/gizli veri bulundu, bkz runner.log" 2>/dev/null; }; }; true ) 8>"$S/git.lock"; }

deps_done(){ # $1 task file
  local d; for d in $(field "$1" deps | tr ',' ' '); do
    [ "$(field "$T/$d.md" status)" = done ] || return 1; done; return 0; }

LANES=${LANES:-4}   # parallel task lanes; phone/gradle/pc-display tasks never overlap
RUN_D=$S/running
# resources a task needs exclusively (from needs_phone + its accept script)
task_res(){ local f=$1 a; a=$(field "$f" accept)
  [ "$(field "$f" needs_phone)" = yes ] && echo phone
  [ "$(field "$f" needs_emulator)" = yes ] && echo emulator
  { [ "$(field "$f" needs_tablet)" = yes ] || grep -qs 'TABLET_SERIAL' "$R/$a"; } && { echo tablet; true; } || { grep -qs 'adb' "$R/$a" && echo phone; }
  grep -qs 'gradlew' "$R/$a" && echo gradle
  if ! haiku_ok && ! gemini_ok && ! oc_pick >/dev/null && router_limited && local_ok && local_eligible "$f"; then echo pcdisplay; fi   # local LLM uses the Arc GPU (only when haiku+router unavailable)
  { [ "$(field "$f" needs_phone)" = yes ] || [ "$(field "$f" needs_tablet)" = yes ]; } || { grep -qsE 'lodos-wl|phoc|phosh|pc-desktop|pc-guest|wayland' "$R/$a" "$f" && echo pcdisplay; }
  true; }
res_busy(){ local r; for r in $(task_res "$1" | sort -u); do grep -qsx "$r" "$RUN_D"/* && return 0; done; return 1; }

next_task(){
  local f st id pr rsv="" a
  [ -f "$O/PAUSE" ] && return 1   # user pause: start nothing new (rm orch/PAUSE to resume)
  for st in doing todo; do
    for f in $(for g in "$T"/T*.md; do echo "$(grep -m1 -oP '^prio: *\K[0-9]+' "$g" 2>/dev/null || echo 50) $g"; done | sort -n -k1,1 -k2,2 | cut -d" " -f2); do   # user 12-10: prio: N (lower first), then id
      [ "$(field "$f" status)" = "$st" ] || continue
      id=$(basename "$f" .md); [ -e "$RUN_D/$id" ] && continue
      deps_done "$f" || continue
      a=$(field "$f" after); [ -n "$a" ] && [ "$(date +%s)" -lt "$a" ] && continue   # after: <epoch> = not before (e.g. agy quota reset)
      pr=$(grep -m1 -oP '^prio: *\K[0-9]+' "$f" || echo 50)
      # urgent (prio<30) task waiting -> its exclusive resources stay reserved; lower-prio tasks can't grab them (12-11: Qwen T490 held gradle 4h while T620 waited)
      if [ "$pr" -ge 30 ] && [ -n "$rsv" ] && task_res "$f" | grep -qxF -f <(echo "$rsv" | tr ' ' '\n' | grep .); then continue; fi
      if [ "$pr" -lt 30 ]; then rsv="$rsv $(task_res "$f" | tr '\n' ' ')"; fi
      if [ "${id#T}" -ge 441 ] 2>/dev/null && ! grep -qE '^REUSE=.{10,}' "$f"; then log "SKIP $id: no REUSE= line (user rule: vendor existing code, don't reimplement)"; continue; fi
      if [ "$(field "$f" needs_phone)" = yes ] && ! phone_ok; then continue; fi
      if [ "$(field "$f" needs_emulator)" = yes ] && ! emu_ok; then continue; fi
      if [ "$(field "$f" needs_tablet)" = yes ] && ! tablet_ok; then continue; fi
      res_busy "$f" && continue
      echo "$f"; return 0
    done
  done
  return 1
}

# agy output -> SUCCESS | QUOTA | FAIL
agy_status(){ python3 -I - "$1" <<'PY'
import json,sys,re
t=open(sys.argv[1],errors='ignore').read()
try:
    j=json.loads(t[t.find('{'):]); st=j.get('status','')
except Exception: st=''
if st=='SUCCESS': print('SUCCESS'); sys.exit()
print('QUOTA' if re.search(r'quota|rate.?limit|resource.?exhausted|\b429\b|exceeded|out of credits',t,re.I) else 'FAIL')
PY
}

maybe_shutdown(){ # $1 reason
  log "SHUTDOWN-CHECK reason=$1"; checklist; commit "runner: $1"
  if [ -f "$O/NO_SHUTDOWN" ]; then # idle-wait (no exit): phone tasks resume on replug; re-review every 2h
    log "NO_SHUTDOWN present -> idle wait"; local i=0
    until next_task >/dev/null || [ -f "$S/restart_request" ] || [ $i -ge 120 ]; do sleep 60; i=$((i+1)); done; return 0; fi
  if [ -f "$S/hold_shutdown_until" ] && [ "$(date +%s)" -lt "$(cat "$S/hold_shutdown_until")" ]; then
    log "HOLD shutdown (codex hesap degisimi bekleniyor, until $(date -d @"$(cat "$S/hold_shutdown_until")" +%H:%M))"; sleep 300; return 0; fi
  local a
  a=$(timeout 300 notify-send -u critical -a LodOS -A cancel="İptal et" --wait \
      "LodOS" "Sebep: $1. Bilgisayar 5 dakika içinde kapanacak." 2>/dev/null)
  if [ "$a" = cancel ]; then log "shutdown cancelled by user -> exit"; exit 0; fi
  log "POWEROFF"; systemctl poweroff; exit 0
}

AGY_COOLDOWN=${AGY_COOLDOWN:-10800}
CODEX_COOLDOWN=${CODEX_COOLDOWN:-18000}
CODEX=$HOME/.local/bin/codex
# touch orch/AGY_OFF / orch/CODEX_OFF to disable an implementer manually
agy_limited(){ [ -n "${AGY_SKIP:-}" ] || [ -f "$O/AGY_OFF" ] || { [ -s "$S/agy_only" ] && ! grep -qw -- "${id:-none}" "$S/agy_only"; } ||   # state/agy_only = task ids allowed to spend agy quota (user 12-11: video)
  { [ -f "$S/agy_limited_until" ] && [ "$(date +%s)" -lt "$(cat "$S/agy_limited_until")" ]; }; }
codex_limited(){ [ -n "${CODEX_SKIP:-}" ] || [ -f "$O/CODEX_OFF" ] || [ ! -x "$CODEX" ] || { [ -f "$S/codex_limited_until" ] && [ "$(date +%s)" -lt "$(cat "$S/codex_limited_until")" ]; }; }
GROK_COOLDOWN=${GROK_COOLDOWN:-18000}
GROK=$HOME/.local/bin/grok
grok_limited(){ [ -f "$O/GROK_OFF" ] || [ ! -x "$GROK" ] || { [ -f "$S/grok_limited_until" ] && [ "$(date +%s)" -lt "$(cat "$S/grok_limited_until")" ]; }; }
# local implementer (ollama via codex --oss): only cheap, non-GPU/non-device tasks; never the last attempt. touch orch/LOCAL_OFF to disable
# backend: llama.cpp server (user unit llama-coder.service, port 8089, MoE experts partly on CPU; ~1.4x ollama), started on demand, stopped after
LOCAL_MODEL=${LOCAL_MODEL:-qwen4-lodos}   # user 12-08: Qwen4-35B-A3B via llama-qwen4.service + Claude Code (claudex profile claude_qwen)
local_ok(){ [ ! -f "$O/LOCAL_OFF" ] && [ ! -s "$S/qwen_busy" ] && [ ! -f "$S/qwen_chat" ] && [ -f "$HOME/models/qwen4/Qwen4-35B-A3B-UD-IQ4_XS-00001-of-00002.gguf" ] && [ -x "$HOME/development/llama.cpp/build/bin/llama-server" ]; }
local_up(){ systemctl --user start llama-qwen4; local i; for i in $(seq 90); do curl -s -m 2 127.0.0.1:8089/health | grep -q ok && return 0; sleep 2; done; return 1; }
local_eligible(){ local f=$1 m a; m=$(field "$f" model); a=$(field "$f" accept)
  [ "$(field "$f" needs_emulator)" = yes ] && { [ "$(field "$f" local)" != no ]; return; }   # user 12-10: emulator is not the real phone -> any model ok
  [ "$(field "$f" needs_phone)" = yes ] || [ "$(field "$f" needs_tablet)" = yes ] && return 1
  grep -qsE 'adb|TABLET_SERIAL|lodos-wl|phoc|phosh|pc-desktop|pc-guest|wayland|vulkan|zink|ICD|/dev/dri' "$R/$a" && return 1
  [ "$(field "$f" local)" != no ]; }   # user 12-08: Qwen4 takes any non-device, non-GPU task (opt out with local: no)
# 9router (local gateway, free Gemini API): key in orch/local/9router.key; touch orch/ROUTER_OFF to disable
ROUTER_MODELS=${ROUTER_MODELS:-"gemini/gemini-4-hydrogen gemini/gemini-3.8-flash gemini/gemini-3.7-flash gemini/gemini-4-argon"}   # groq: = direct Groq provider (key orch/local/groq.key)   # tried in order; per-model 10min cooldown on quota (ROUTER_COOLDOWN)
router_pick(){ local m k; for m in $ROUTER_MODELS; do case $m in groq:*) [ -s "$O/local/groq.key" ] || continue;; esac; k="$S/router_limited_until.$(echo "$m" | tr '/' '_')"; { [ -f "$k" ] && [ "$(date +%s)" -lt "$(cat "$k")" ]; } || { echo "$m"; return 0; }; done; return 1; }
router_limited(){ [ -f "$O/ROUTER_OFF" ] || ! router_pick >/dev/null; }
codex_quota(){ grep -qiE "usage limit|rate.?limit|quota|too many requests|\b429\b|purchase more credits|try again (at|in)" "$1"; }
claude_limited(){ grep -qiE 'usage limit|limit reached|rate.?limit|out of (extra )?usage|resets? (at|in)' "$1" \
  && grep -qE '"is_error": *true' "$1"; }

# z.ai via claudex (user 2026-11-29): keys in ~/.claudex/profiles/claude-zai/.env; touch orch/ZAI_OFF to disable
# MiniMax (paid, user's $5 top-up 12-11): ONLY tasks with impl: minimax; key in ~/.claudex/profiles/claude-minimax/.env (user pastes, never read);
# spend guard = run counter state/minimax_runs vs MINIMAX_MAX_RUNS; balance/auth error -> orch/MINIMAX_OFF
# 12-11: via OpenCode harness (user: more efficient than Claude Code) + OpenRouter (key via `opencode auth login`, never read)
MINIMAX_MODEL=${MINIMAX_MODEL:-openrouter/anthropic/claude-haiku-5.5}   # 12-11 user: Haiku 5.5 default (cheaper than M3)
mm_ok(){ [ ! -f "$O/MINIMAX_OFF" ] && opencode auth list 2>/dev/null | grep -q "^OpenRouter" && [ "$(cat "$S/minimax_busy" 2>/dev/null | grep -c .)" -lt "${MINIMAX_PAR:-2}" ] && [ "$(cat "$S/minimax_runs" 2>/dev/null || echo 0)" -lt "${MINIMAX_MAX_RUNS:-30}" ]; }
zai_ok(){ [ ! -f "$O/ZAI_OFF" ] && [ -x "$O/claudex-run.sh" ] && [ -f "$HOME/.claudex/profiles/claude-zai/.env" ] && [ ! -s "$S/zai_busy" ] \
  && ! { [ -f "$S/zai_limited_until" ] && [ "$(date +%s)" -lt "$(cat "$S/zai_limited_until")" ]; }; }
orf_ok(){ [ ! -f "$O/ORFREE_OFF" ] && [ -x "$O/claudex-run.sh" ] && [ -f "$HOME/.claudex/profiles/claude-openrouter/.env" ] && [ ! -s "$S/orf_busy" ] \
  && ! { [ -f "$S/orf_limited_until" ] && [ "$(date +%s)" -lt "$(cat "$S/orf_limited_until")" ]; }; }
# Claude Haiku via subscription (user 2026-11-28): only while 5h utilization < HAIKU_5H_CAP and 7d < HAIKU_7D_CAP; touch orch/HAIKU_OFF to disable
CLAUDE=$HOME/.local/bin/claude
claude_util_save(){ grep '"rate_limit_event"' "$1" | tail -1 | python3 -c 'import sys,json
try:
  w=json.loads(sys.stdin.read())["rate_limit_info"]["unifiedWindows"]; print(w["five_hour"]["utilization"],w["five_hour"]["resetsAt"],w["seven_day"]["utilization"],w["seven_day"]["resetsAt"])
except Exception: sys.exit(1)' > "$S/claude_util.tmp" && mv "$S/claude_util.tmp" "$S/claude_util"; rm -f "$S/claude_util.tmp"; }
haiku_hit(){ grep '"rate_limit_event"' "$1" | tail -1 | grep -q '"status":"rejected"' \
  || grep '"type":"result"' "$1" | tail -1 | grep -qiE '"is_error":true.*(usage limit|limit reached|out of (extra )?usage)'; }
h7cap(){ cat "$S/haiku_7d_cap" 2>/dev/null || echo "${HAIKU_7D_CAP:-0.60}"; }   # coord 12-09: weekly cap overridable via state file (user budget)
haiku_ok(){ [ -n "${HAIKU_SKIP:-}" ] && return 1; [ -f "$O/CLAUDE_OFF" ] && return 1; [ -f "$O/HAIKU_OFF" ] && [ "${id:-}" != "${ot:-$(cat "$S/opus_task" 2>/dev/null)}" ] && return 1; local now u5=0 r5=0 u7=0 r7=0; now=$(date +%s)
  [ -f "$S/haiku_limited_until" ] && [ "$now" -lt "$(cat "$S/haiku_limited_until")" ] && return 1
  [ -s "$S/claude_util" ] && read -r u5 r5 u7 r7 < "$S/claude_util"
  [ "$now" -ge "${r5%.*}" ] && u5=0; [ "$now" -ge "${r7%.*}" ] && u7=0
  # pacing: weekly allowance grows linearly over the week (+5% head start) so Haiku runs all 7 days
  local el=0; [ "${r7%.*}" -gt 0 ] && el=$(( now - (${r7%.*} - 604800) ))
  # state/haiku_pace_off = <task id>: weekly pacing off for THAT task only (user one-off boost);
  # $id is run_task's local (bash dynamic scope); unset in lane selection -> paced there
  local po=0 pt; pt=$(cat "$S/haiku_pace_off" 2>/dev/null) && [ -n "$pt" ] && [ "${id:-}" = "$pt" ] && po=1
  # state/haiku_pace_until = epoch: pacing off for ALL tasks until then (user boost window)
  [ -n "${ot:-}" ] && [ "${id:-}" = "$ot" ] && po=1   # opus lead/escalation: flat weekly cap HAIKU_7D_CAP (user 12-03: 0.60)
  pt=$(cat "$S/haiku_pace_until" 2>/dev/null) && [ -n "$pt" ] && [ "$now" -lt "$pt" ] && po=1
  awk -v a="$u5" -v b="$u7" -v c="$( [ "${id:-}" = "${ot:-$(cat "$S/opus_task" 2>/dev/null)}" ] && echo "${OPUS_5H_SOFT:-0.90}" || echo "${HAIKU_5H_CAP:-0.85}")" -v d="$(h7cap)" -v e="$el" -v po="$po" \
    'BEGIN{p=0.05+d*e/604800; if(p>d||e<=0||po==1||ENVIRON["HAIKU_PACE"]=="0")p=d; exit !(a<c && b<p)}'; }

# Gemini CLI (official, AI Pro OAuth; login via orch/gemini-login.sh); touch orch/GEMINI_OFF to disable
GEMINI=$HOME/.nvm/versions/node/v24.19.0/bin/gemini
gemini_ok(){ [ ! -f "$O/GEMINI_OFF" ] && [ -x "$GEMINI" ] && [ -s "$HOME/.gemini/oauth_creds.json" ] && ! { [ -f "$S/gemini_limited_until" ] && [ "$(date +%s)" -lt "$(cat "$S/gemini_limited_until")" ]; }; }

# OpenCode free models (opencode run, chat-completions native; no key). touch orch/OC_OFF to disable
OC_MODELS=${OC_MODELS:-"opencode/deepseek-v4.1-flash-free opencode/mimo-v2.6-flash-free opencode/nemotron-3-ultra-free"}
oc_pick(){ local m k; [ -f "$O/OC_OFF" ] && return 1; command -v opencode >/dev/null || return 1
  for m in $OC_MODELS; do k="$S/oc_limited_until.$(echo "$m" | tr '/' '_')"; { [ -f "$k" ] && [ "$(date +%s)" -lt "$(cat "$k")" ]; } || { echo "$m"; return 0; }; done; return 1; }

# Antigravity Claude models (separate quota from agy Gemini): escalation for hard/failing tasks. touch orch/AGYC_OFF to disable
AGYC_SONNET=${AGYC_SONNET:-claude-sonnet-5-5-high}; AGYC_OPUS=${AGYC_OPUS:-claude-opus-5-5-high}
agyc_ok(){ [ ! -f "$O/AGYC_OFF" ] && [ -x "$AGY" ] && ! { [ -f "$S/agyc_limited_until.$1" ] && [ "$(date +%s)" -lt "$(cat "$S/agyc_limited_until.$1")" ]; }; }

review(){
  bash "$O/review.sh"; local rc=$?
  [ $rc -eq 0 ] && echo 0 > "$S/since_review"
  return $rc   # 0 ok, 2 claude limit, other fail
}

run_task(){
  local f=$1 id att max model acc out prompt st prev
  id=$(field "$f" id); att=$(field "$f" attempts); max=$(field "$f" max)
  model=$(field "$f" model); acc=$(field "$f" accept)
  att=$((att+1)); setf "$f" attempts "$att"; setf "$f" status doing; checklist
  local t0; t0=$(date +%s)   # logcat-check window (phone tasks)
  # cheapest first (user 12-02): a1-a2 neon, a3+ carbon, last attempt agy Sonnet (fallback carbon); no agy Opus
  if [ "$att" -ge 3 ]; then model=gemini-4-carbon-high; else model=gemini-4-neon-high; fi
  prev=""; [ -f "$L/$id.accept.log" ] && prev="Previous attempt's accept-script output (tail):
$(tail -40 "$L/$id.accept.log")"
  prompt="You are a LodOS implementation agent. First read /mnt/SSD/LodOS/GEMINI.md (rules). Your task file: $f (attempt $att/$max). Do the task described in it. Acceptance is checked afterwards by: $acc
$prev"
  out="$L/$id.a$att.json"
  local AGYC="" ot; ot=$(cat "$S/opus_task" 2>/dev/null)
  # impl: <agy|codex|haiku|free|opus-lead> = best-fit implementer chosen by reviewer (user 12-02).
  # Honored on attempts 1-2 (opus-lead always); unavailable or a3+ -> normal chain. Skips are dynamic-scope locals.
  local impl AGY_SKIP="" CODEX_SKIP="" HAIKU_SKIP=""; impl=$(field "$f" impl)
  [ "$impl" = opus-lead ] && ot=$id
  # user 12-03: ids in state/opus_escalate -> Opus lead from attempt 3 (after 2 non-Claude fails); haiku_ok keeps weekly < HAIKU_7D_CAP
  [ "$att" -ge 2 ] && [ "$(grep -m1 -oP '^prio: *\K[0-9]+' "$f" || echo 50)" -le 45 ] && ot=$id   # user 12-10: attempts 2+ -> Opus lead, only release-critical (prio<=45) so the budget lasts to the alpha
  # user 12-02: minimal Claude -> Claude implementer only for impl=haiku or the opus-lead task
  [ "$impl" = haiku ] || [ "$id" = "$ot" ] || HAIKU_SKIP=1   # user 12-10 23:00: Haiku only for impl=haiku (release-critical); free tasks wait for Qwen/free models
  if [ "$att" -lt 3 ]; then case "$impl" in
    codex) codex_limited || AGY_SKIP=1 ;;
    haiku) haiku_ok && { AGY_SKIP=1; CODEX_SKIP=1; } ;;
    free)  { oc_pick >/dev/null || zai_ok || ! router_limited || { local_ok && local_eligible "$f"; }; } && { AGY_SKIP=1; CODEX_SKIP=1; HAIKU_SKIP=1; } ;;
  esac; fi
  [ -n "$impl" ] && log "ROUTE $id a$att impl=$impl skip=${AGY_SKIP:+agy}${CODEX_SKIP:+,codex}${HAIKU_SKIP:+,haiku}"
  if [ "$id" = "$ot" ]; then :   # opus_task: Claude Opus lead (haiku branch) even when agy/codex are up
  elif [ "$att" -ge "$max" ] && agyc_ok "$AGYC_SONNET"; then AGYC=$AGYC_SONNET; fi
  if [ -n "$AGYC" ]; then
    log "RUN $id a$att implementer=agy-claude ($AGYC, escalation)"
    timeout 3h "$AGY" -p "IMPLEMENTER MODE (runner): you implement this task yourself. $prompt" --model "$AGYC" --output-format json \
       --dangerously-skip-permissions --add-dir "$R" </dev/null >"$out" 2>&1
    st=$(agy_status "$out"); log "AGYC $id a$att -> $st"
    if [ "$st" = QUOTA ] || grep -qi 'quota reached' "$out"; then
      setf "$f" attempts "$((att-1))"; setf "$f" status todo
      echo $(( $(date +%s) + 21600 )) > "$S/agyc_limited_until.$AGYC"
      log "agy-claude quota $AGYC -> off 6h"; return 0
    fi
  elif [ "$impl" = minimax ] && mm_ok; then
    echo "$id" >> "$S/minimax_busy"; echo $(( $(cat "$S/minimax_runs" 2>/dev/null || echo 0) + 1 )) > "$S/minimax_runs"   # 12-11: up to MINIMAX_PAR parallel (phone exclusivity is the runner resource lock)
    local mm=$MINIMAX_MODEL; case "$(field "$f" model)" in openrouter/*) mm=$(field "$f" model);; esac   # per-task paid model (e.g. Haiku 5.5)
    log "RUN $id a$att implementer=minimax ($mm) run $(cat "$S/minimax_runs")/${MINIMAX_MAX_RUNS:-30}"
    local BW="bwrap --ro-bind / / --dev /dev --proc /proc --bind $R $R --bind /tmp /tmp --die-with-parent" d
    for d in "$HOME/.cache" "$HOME/.cargo" "$HOME/.gradle" "$HOME/.local/share/opencode" "$HOME/.local/state/opencode" "$HOME/.config/opencode" "$XDG_RUNTIME_DIR"; do [ -e "$d" ] && BW="$BW --bind $d $d"; done
    # shortcut: no turn cap in opencode run -> 2h timeout + spend limit on the OpenRouter key
    ( cd "$R" && timeout 2h $BW opencode run -m "$mm" "IMPLEMENTER MODE (runner): you implement this task yourself. $prompt" ) </dev/null >"$out" 2>&1 &
    local mpid=$!
    # hang guard (12-11: M3 run sat 25 min with no output): no log growth for 20 min -> kill
    while kill -0 $mpid 2>/dev/null; do sleep 60; [ $(( $(date +%s) - $(stat -c %Y "$out") )) -gt 1200 ] && { log "MINIMAX $id stalled 20m -> kill"; pkill -P $mpid; kill $mpid; }; done
    wait $mpid; local mrc=$?; sed -i "/^$id\$/d" "$S/minimax_busy"
    if tail -40 "$out" | grep -qiE 'insufficient (credits|balance)|\b402\b|\b401\b|key expired|unauthori[sz]ed|invalid.?api.?key|no auth'; then
      setf "$f" attempts "$((att-1))"; setf "$f" status todo; touch "$O/MINIMAX_OFF"; log "minimax balance/auth error (rc=$mrc) -> MINIMAX_OFF"; return 0
    fi
    log "MINIMAX $id a$att finished rc=$mrc"
  elif [ "$impl" = minimax ]; then
    # paid task waits for MiniMax (busy/off) instead of burning attempts on free models; frees its resources meanwhile
    setf "$f" attempts "$((att-1))"; setf "$f" status todo; : > "$RUN_D/$id"; sleep 300; return 0
  elif { { agy_limited && codex_limited; } || [ "$id" = "$ot" ]; } && haiku_ok; then
    # state/opus_until = epoch: retries (attempt>=2) use Opus until then (user boost window for stuck tasks)
    local hm=${HAIKU_MODEL:-haiku} ou; ou=$(cat "$S/opus_until" 2>/dev/null)
    # state/opus_task = <task id>: that task's retries always use Opus (user-approved per task)
    [ "$att" -ge 2 ] && [ -n "$ou" ] && [ "$(date +%s)" -lt "$ou" ] && hm=opus
    # opus_task: Opus LEADS from attempt 1 and delegates the work to sonnet/haiku subagents (user 12-02)
    local lead=""; if [ "$id" = "$ot" ]; then hm=opus
      lead="LEAD MODE: you are the Opus lead. Do NOT write code, edit files or run long builds yourself. Read the task, make a short plan, then delegate each concrete step to a subagent via the Agent tool: FIRST with model \"haiku\"; if that haiku subagent fails or its result does not hold up when you verify it, redo the same step with model \"sonnet\" (user 12-10: haiku first, sonnet on first failure). Give each subagent exact file paths, commands, the GEMINI.md rules and the expected output. Review their reports, verify key results cheaply yourself (read logs, run the accept script), then iterate until accept PASS or you hit a real blocker (write it to the task NOTES). "; fi
    # user 12-02: opus lead soft cap = 5h utilization 0.90; watcher flags it, lead may exceed only to finish
    local wpid=""; if [ -n "$lead" ]; then rm -f "$S/opus_soft_stop"
      lead="${lead}BUDGET: before every new subagent delegation run \`test -f $S/opus_soft_stop\`. If it exists the user's Claude budget passed (5h ${OPUS_5H_SOFT:-0.90} or weekly $(h7cap)): continue ONLY if the task is about to finish (accept likely PASS within one more short step); otherwise write progress + exact next step to the task NOTES and end now. "
      ( while sleep 30; do u=$(grep -o '"five_hour":{"utilization":[0-9.]*' "$out" 2>/dev/null | tail -1 | cut -d: -f3)
          w=$(grep -o '"seven_day":{"utilization":[0-9.]*' "$out" 2>/dev/null | tail -1 | cut -d: -f3)
          [ -n "$u" ] && awk -v u="$u" -v w="${w:-0}" -v c="${OPUS_5H_SOFT:-0.90}" -v d="$(h7cap)" 'BEGIN{exit !(u>=c || w>=d)}' && { touch "$S/opus_soft_stop"; log "OPUS $id util 5h=$u 7d=$w >= soft cap -> opus_soft_stop"; exit; }
        done ) & wpid=$!; fi
    log "RUN $id a$att implementer=haiku model=$hm ($(cat "$S/claude_util" 2>/dev/null))"
    ( cd "$R" && timeout 3h "$CLAUDE" -p "IMPLEMENTER MODE (runner): ${lead:-you implement this task yourself. }$prompt" --model "$hm" \
       --output-format stream-json --verbose --dangerously-skip-permissions ) </dev/null >"$out" 2>&1
    local hrc=$?; [ -n "$wpid" ] && kill "$wpid" 2>/dev/null; claude_util_save "$out"
    if haiku_hit "$out"; then
      setf "$f" attempts "$((att-1))"; setf "$f" status todo
      cp "$out" "$L/$id.a$att.haikulimit.json"; echo $(( $(date +%s) + 3600 )) > "$S/haiku_limited_until"
      log "haiku claude limit (rc=$hrc) -> off 1h"; return 0
    fi
    log "HAIKU $id a$att finished rc=$hrc util=$(cat "$S/claude_util" 2>/dev/null)"
  elif agy_limited && codex_limited && oc_pick >/dev/null; then
    local OCM; OCM=$(oc_pick)
    log "RUN $id a$att implementer=opencode ($OCM)"
    # sandbox: whole FS read-only except repo, /tmp, build caches and opencode state (a test run deleted files outside its dir)
    local BW="bwrap --ro-bind / / --dev /dev --proc /proc --bind $R $R --bind /tmp /tmp --die-with-parent" d
    for d in "$HOME/.cache" "$HOME/.cargo" "$HOME/.gradle" "$HOME/.local/share/opencode" "$HOME/.local/state/opencode" "$HOME/.config/opencode" "$XDG_RUNTIME_DIR"; do [ -d "$d" ] && BW="$BW --bind $d $d"; done
    ( cd "$R" && timeout 3h $BW opencode run -m "$OCM" "IMPLEMENTER MODE (runner): you implement this task yourself. $prompt" ) </dev/null >"$out" 2>&1
    local orc=$?
    if [ $orc -ne 0 ] && grep -qiE 'usage limit|rate.?limit|\b429\b|quota|too many requests|insufficient|exhausted' "$out"; then
      setf "$f" attempts "$((att-1))"; setf "$f" status todo
      local m2; if grep -qi 'free usage limit' "$out"; then   # shared across all opencode free models
        for m2 in $OC_MODELS; do echo $(( $(date +%s) + 14400 )) > "$S/oc_limited_until.$(echo "$m2" | tr '/' '_')"; done
        log "opencode FREE usage limit (shared) -> all free models off 4h"
      else echo $(( $(date +%s) + 1800 )) > "$S/oc_limited_until.$(echo "$OCM" | tr '/' '_')"; log "opencode quota (rc=$orc) $OCM -> cooldown 30m"; fi
      return 0
    fi
    log "OPENCODE $id a$att finished rc=$orc"
  elif agy_limited && codex_limited && [ "$att" -lt "$((max))" ] && local_ok && local_eligible "$f"; then
    # Qwen4 local (free, 24/7): OpenCode harness (user 12-10: lighter than Claude Code), config orch/qwen-opencode-impl.json; one task at a time
    echo "$id" > "$S/qwen_busy"; log "RUN $id a$att implementer=qwen ($LOCAL_MODEL)"
    local_up || log "LOCAL llama-qwen4 failed to start"
    local BW="bwrap --ro-bind / / --dev /dev --proc /proc --bind $R $R --bind /tmp /tmp --die-with-parent" d
    for d in "$HOME/.cache" "$HOME/.cargo" "$HOME/.gradle" "$HOME/.local/share/opencode" "$HOME/.local/state/opencode" "$HOME/.config/opencode" "$XDG_RUNTIME_DIR"; do [ -e "$d" ] && BW="$BW --bind $d $d"; done
    ( cd "$R" && timeout 4h $BW env OPENCODE_CONFIG="$O/qwen-opencode-impl.json" opencode run "IMPLEMENTER MODE (runner): you implement this task yourself. $prompt" ) </dev/null >"$out" 2>&1
    local qrc=$?; rm -f "$S/qwen_busy"; [ -f "$S/qwen_chat" ] || systemctl --user stop llama-qwen4   # user 12-08: free RAM/CPU when idle
    log "QWEN $id a$att finished rc=$qrc"
  elif agy_limited && codex_limited && zai_ok; then
    # z.ai GLM (free flash model) via claudex profile, Claude Code harness; 1 lane at a time; bwrap like opencode
    echo "$id" > "$S/zai_busy"; log "RUN $id a$att implementer=zai (${ZAI_MODEL:-glm-4.7-flash})"
    local BW="bwrap --ro-bind / / --dev /dev --proc /proc --bind $R $R --bind /tmp /tmp --die-with-parent" d
    for d in "$HOME/.cache" "$HOME/.cargo" "$HOME/.gradle" "$HOME/.local/share/opencode" "$HOME/.local/state/opencode" "$HOME/.config/opencode" "$XDG_RUNTIME_DIR"; do [ -e "$d" ] && BW="$BW --bind $d $d"; done
    ( cd "$R" && timeout 3h $BW "$O/claudex-run.sh" claude_zai -p "IMPLEMENTER MODE (runner): you implement this task yourself. $prompt" \
       --model "${ZAI_MODEL:-glm-4.7-flash}" --output-format stream-json --verbose --dangerously-skip-permissions ) </dev/null >"$out" 2>&1
    local zrc=$?; rm -f "$S/zai_busy"
    if grep '"type":"result"' "$out" | tail -1 | grep -qiE '"is_error":true.*(429|rate.?limit|quota|insufficient|balance|exceeded|overloaded|529)'; then
      setf "$f" attempts "$((att-1))"; setf "$f" status todo
      echo $(( $(date +%s) + 3600 )) > "$S/zai_limited_until"; log "zai quota (rc=$zrc) -> cooldown 1h"; return 0
    fi
    log "ZAI $id a$att finished rc=$zrc"
  elif agy_limited && codex_limited && orf_ok; then
    # OpenRouter Free Models Router (~50 req/day w/o credits) via claudex profile, Claude Code harness; 1 lane at a time; bwrap like opencode
    echo "$id" > "$S/orf_busy"; log "RUN $id a$att implementer=orfree (openrouter/free)"
    local BW="bwrap --ro-bind / / --dev /dev --proc /proc --bind $R $R --bind /tmp /tmp --die-with-parent" d
    for d in "$HOME/.cache" "$HOME/.cargo" "$HOME/.gradle" "$HOME/.local/share/opencode" "$HOME/.local/state/opencode" "$HOME/.config/opencode" "$XDG_RUNTIME_DIR"; do [ -e "$d" ] && BW="$BW --bind $d $d"; done
    ( cd "$R" && timeout 3h $BW "$O/claudex-run.sh" claude_openrouter -p "IMPLEMENTER MODE (runner): you implement this task yourself. $prompt" \
       --model openrouter/free --output-format stream-json --verbose --dangerously-skip-permissions ) </dev/null >"$out" 2>&1
    local orc2=$?; rm -f "$S/orf_busy"
    if grep '"type":"result"' "$out" | tail -1 | grep -qiE '"is_error":true.*(429|rate.?limit|quota|insufficient|balance|exceeded)'; then
      setf "$f" attempts "$((att-1))"; setf "$f" status todo
      echo $(( $(date +%s) + 21600 )) > "$S/orf_limited_until"; log "orfree quota (rc=$orc2) -> cooldown 6h"; return 0
    fi
    log "ORFREE $id a$att finished rc=$orc2"
  elif agy_limited && codex_limited && gemini_ok; then
    log "RUN $id a$att implementer=gemini-cli"
    ( cd "$R" && PATH=$(dirname "$GEMINI"):$PATH timeout 3h "$GEMINI" -p "IMPLEMENTER MODE (runner): you implement this task yourself. $prompt" \
       --approval-mode yolo -o json ) </dev/null >"$out" 2>&1
    local grc2=$?
    if [ $grc2 -ne 0 ] && grep -qiE 'RESOURCE_EXHAUSTED|quota|rate.?limit|\b429\b|exhausted your' "$out"; then
      setf "$f" attempts "$((att-1))"; setf "$f" status todo
      echo $(( $(date +%s) + 3600 )) > "$S/gemini_limited_until"
      log "gemini-cli quota (rc=$grc2) -> off 1h"; return 0
    fi
    log "GEMINI $id a$att finished rc=$grc2"
  elif agy_limited && codex_limited && ! router_limited; then
    local ROUTER_MODEL ROUTER_MODELS=$ROUTER_MODELS; [ "$att" -ge 3 ] && ROUTER_MODELS="${ROUTER_HARD:-gemini/gemini-4-hydrogen gemini/gemini-4-argon} $ROUTER_MODELS"; ROUTER_MODEL=$(router_pick)
    log "RUN $id a$att implementer=router ($ROUTER_MODEL)"
    local RPROV=ninerouter RM=$ROUTER_MODEL; case $RM in groq:*) RPROV=groq; RM=${RM#groq:};; esac
    GROQ_API_KEY=$(cat "$O/local/groq.key" 2>/dev/null) NINEROUTER_API_KEY=$(cat "$O/local/9router.key") timeout 3h "$CODEX" exec -c model_provider=$RPROV -m "$RM" -s workspace-write --skip-git-repo-check -C "$R" \
       -c sandbox_workspace_write.network_access=true \
       -c "sandbox_workspace_write.writable_roots=[\"$HOME/.cargo\",\"$HOME/.gradle\",\"$HOME/.cache\",\"/tmp\"]" \
       "IMPLEMENTER MODE (runner): you implement this task yourself. $prompt" </dev/null >"$out" 2>&1
    local rrc=$?
    if [ $rrc -ne 0 ] && { codex_quota "$out" || grep -qE "UNAUTHENTICATED|API key not valid|high demand|\b503\b" "$out"; }; then
      setf "$f" attempts "$((att-1))"; setf "$f" status todo
      echo $(( $(date +%s) + ${ROUTER_COOLDOWN:-600} )) > "$S/router_limited_until.$(echo "$ROUTER_MODEL" | tr '/' '_')"
      log "router quota (rc=$rrc) $ROUTER_MODEL -> cooldown ${ROUTER_COOLDOWN:-600}s"; return 0
    fi
    log "ROUTER $id a$att finished rc=$rrc"
  elif agy_limited && ! codex_limited; then
    log "RUN $id a$att implementer=codex (agy off/cooldown)"
    timeout 3h "$CODEX" exec -s workspace-write --skip-git-repo-check -C "$R" \
       -c sandbox_workspace_write.network_access=true \
       -c "sandbox_workspace_write.writable_roots=[\"$HOME/.cargo\",\"$HOME/.gradle\",\"$HOME/.cache\",\"/tmp\"]" \
       "IMPLEMENTER MODE (runner): you implement this task yourself. $prompt" </dev/null >"$out" 2>&1
    local crc=$?
    if [ $crc -ne 0 ] && codex_quota "$out"; then
      setf "$f" attempts "$((att-1))"; setf "$f" status todo
      echo $(( $(date +%s) + CODEX_COOLDOWN )) > "$S/codex_limited_until"
      log "codex quota (rc=$crc) -> next implementer for ${CODEX_COOLDOWN}s"; return 0
    fi
    log "CODEX $id a$att finished rc=$crc"
  elif agy_limited && ! grok_limited; then
    log "RUN $id a$att implementer=grok (agy+codex out)"
    GROK_SANDBOX_AUTO_ALLOW_BASH=1 timeout 3h "$GROK" -p "IMPLEMENTER MODE (runner): you implement this task yourself. $prompt" \
       --cwd "$R" --sandbox lodos --permission-mode acceptEdits --output-format json </dev/null >"$out" 2>&1
    local grc=$?
    if [ $grc -ne 0 ] && codex_quota "$out"; then
      setf "$f" attempts "$((att-1))"; setf "$f" status todo
      echo $(( $(date +%s) + GROK_COOLDOWN )) > "$S/grok_limited_until"
      log "grok quota (rc=$grc) -> next implementer for ${GROK_COOLDOWN}s"; return 0
    fi
    log "GROK $id a$att finished rc=$grc"
  elif agy_limited; then
    # all free implementers out. Claude is coordinator/reviewer only (user directive 2026-11-27): wait or power off
    setf "$f" attempts "$((att-1))"; setf "$f" status todo
    local left=999999 now; now=$(date +%s)
    [ -f "$O/AGY_OFF" ] || { [ -f "$S/agy_limited_until" ] && left=$(( $(cat "$S/agy_limited_until") - now )); }
    [ -f "$O/CODEX_OFF" ] || { [ -f "$S/codex_limited_until" ] && { local c=$(( $(cat "$S/codex_limited_until") - now )); [ $c -lt $left ] && left=$c; }; }
    [ -f "$O/GROK_OFF" ] || { [ -f "$S/grok_limited_until" ] && { local g=$(( $(cat "$S/grok_limited_until") - now )); [ $g -lt $left ] && left=$g; }; }
    [ $left -lt 60 ] && left=60
    if [ "$left" -le 5400 ]; then log "all free implementers out; waiting ${left}s"; sleep "$left"; return 0; fi
    # another lane still working (e.g. zai): don't shutdown/commit-spam, wait (review83)
    : > "$RUN_D/$id"   # parked lane frees its exclusive resources (12-11: T645 held phone+emulator+gradle 1h while waiting for codex)
    if ls "$RUN_D" 2>/dev/null | grep -vqx "$id"; then sleep 600; return 0; fi
    maybe_shutdown "tum ucretsiz kotalar bitti (agy+codex+grok)"
    return 0
  else
    log "RUN $id a$att model=$model"
    # agy 12-02 dropped neon/carbon ids (only Gemini 4 Hydrogen); task files keep logical names
    local am=$model; [ -n "$(field "$f" model)" ] && am=$(field "$f" model)   # agy lists neon/carbon/hydrogen again (12-11); task model: wins
    timeout 3h "$AGY" -p "$prompt" --model "$am" --output-format json \
       --dangerously-skip-permissions --add-dir "$R" >"$out" 2>&1
    st=$(agy_status "$out"); log "AGY $id a$att -> $st"
    if [ "$st" = QUOTA ]; then
      setf "$f" attempts "$((att-1))"; setf "$f" status todo
      echo $(( $(date +%s) + AGY_COOLDOWN )) > "$S/agy_limited_until"
      log "agy quota -> claude takes over for ${AGY_COOLDOWN}s"; return 0
    fi
  fi
  if LC_ALL=C timeout 1h bash "$acc" >"$L/$id.accept.log" 2>&1 && \
     { [ "$(field "$f" needs_phone)" != yes ] || bash "$O/phone/logcat-check.sh" "$t0" >>"$L/$id.accept.log" 2>&1; }; then
    setf "$f" status done; log "DONE $id"; commit "$id: done (a$att)"
    [ "$(field "$f" needs_phone)" = yes ] && bash "$O/phone/push.sh" "LodOS $id HAZIR - telefonda dene, onayla" "$(field "$f" title | cut -c1-80) | $(tail -2 "$L/$id.accept.log" | tr '\n' ' ' | cut -c1-150)" >/dev/null 2>&1 &
  elif [ "$att" -ge "$max" ] || [ "$(field "$f" status)" = blocked ]; then   # implementer may self-block (no blind retries)
    setf "$f" status blocked; log "BLOCKED $id"; commit "$id: blocked"
    [ "$(field "$f" needs_phone)" = yes ] && bash "$O/phone/push.sh" "LodOS $id BLOKE" "$(field "$f" title | cut -c1-80) | $(tail -2 "$L/$id.accept.log" | tr '\n' ' ' | cut -c1-150)" >/dev/null 2>&1 &
  else
    setf "$f" status todo; log "FAIL $id a$att"; commit "$id: wip a$att"; return 0
  fi
  ( flock 8; echo $(( $(cat "$S/since_review" 2>/dev/null || echo 0) + 1 )) > "$S/since_review" ) 8>"$S/count.lock"
}

log "runner start (lanes=$LANES)"
declare -A PIDS=()
if [ -s "$S/lanes.adopt" ]; then   # hot restart: keep lanes still running from the previous runner image
  while read -r id pid; do kill -0 "$pid" 2>/dev/null && [ -e "$RUN_D/$id" ] && PIDS[$id]=$pid; done < "$S/lanes.adopt"
  for f in "$RUN_D"/*; do [ -e "$f" ] && [ -z "${PIDS[$(basename "$f")]:-}" ] && rm -f "$f"; done
  rm -f "$S/lanes.adopt"; log "adopted lanes: ${!PIDS[*]}"
else rm -rf "$RUN_D"; mkdir -p "$RUN_D"; rm -f "$S/zai_busy" "$S/orf_busy"; fi
lane(){ # run one task in background; resource claim file removed on exit
  local f=$1 id; id=$(basename "$f" .md)
  task_res "$f" | sort -u > "$RUN_D/$id"
  ( exec 9>&-; [ "$(field "$f" needs_emulator)" = yes ] && export LODOS_EMU=1; run_task "$f"; rm -f "$RUN_D/$id" ) &
  PIDS[$id]=$!; log "LANE start $id pid=$! res=$(tr '\n' ',' < "$RUN_D/$id")"
}
reap(){ local id; for id in "${!PIDS[@]}"; do
  { kill -0 "${PIDS[$id]}" 2>/dev/null && [ -e "$RUN_D/$id" ]; } || { wait "${PIDS[$id]}" 2>/dev/null; unset "PIDS[$id]"; rm -f "$RUN_D/$id"; }; done; }
while true; do
  reap; checklist
  grep -qsx emulator "$RUN_D"/* && emu_ok   # emulator died under a running emulator task -> start it again
  started=0
  if [ -f "$S/restart_request" ]; then
    rm -f "$S/restart_request"; for id in "${!PIDS[@]}"; do echo "$id ${PIDS[$id]}"; done > "$S/lanes.adopt"
    log "hot restart (running lanes kept: ${!PIDS[*]})"; exec 9>&-; exec "$0"; fi
  while [ "${#PIDS[@]}" -lt "$LANES" ] && f=$(next_task); do lane "$f"; started=1; sleep 5; done
  if [ "$(cat "$S/since_review" 2>/dev/null || echo 0)" -ge "$REVIEW_EVERY" ] && [ "$(date +%s)" -ge "${NEXT_REVIEW_TRY:-0}" ]; then
    NEXT_REVIEW_TRY=$(( $(date +%s) + 900 ))   # failed/limited review retried at most every 15 min
    review
    continue
  fi
  if [ "${#PIDS[@]}" -gt 0 ] || [ $started = 1 ]; then sleep 30; continue; fi
  # nothing running and nothing runnable: let Claude plan more work
  if [ -f "$O/PAUSE" ]; then sleep 60; continue; fi   # paused: no review, no shutdown
  review; rc=$?
  next_task >/dev/null && continue
  if [ $rc -eq 2 ]; then maybe_shutdown "is yok, Claude limiti dolu"; fi
  maybe_shutdown "kuyrukta calisabilir gorev yok"
done
