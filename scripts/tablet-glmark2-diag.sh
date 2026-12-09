#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Usage: TABLET_SERIAL=<tablet-serial> [GLMARK2_SIZE=1280x720] scripts/tablet-glmark2-diag.sh
# Needs: phone (tablet), gpu (Adreno/Turnip)
# Copyright (C) 2026 LodOS contributors
# T170: glmark2 per-frame overhead diagnosis on the tablet (zink -> glibc Turnip -> KGSL).
# Same binary/size as scripts/tablet-glmark2.sh (T162). Runs one variant per entry in VARIANTS,
# samples Adreno devfreq cur_freq/gpu_load from the host every 2 s, and writes a table to
# docs/research/turnip-tablet.md `## perf diag (T170)`. Keeper: an input keyevent every 20 s keeps
# the screen awake (keeper sees user activity, never dims). No system settings are changed.
set -euo pipefail
source "$(dirname "$0")/tablet-guest-lib.sh"

GM_BIN=/opt/lodos-glmark2/bin/glmark2-es2-null
SIZE=${GLMARK2_SIZE:-1280x720}
OUT=build/glmark2-diag; mkdir -p "$OUT"
SAMP="$OUT/freq.log"; : > "$SAMP"

# name|env assignments (space separated, may be empty)|glmark2 extra args
VARIANTS=(
  "baseline||"
  "frame-end=none||--frame-end=none"
  "off-screen=8||--off-screen=8"
  "frame-end=finish||--frame-end=finish"
  "mesa_glthread=true|mesa_glthread=true|"
  "glthread+frame-end=none|mesa_glthread=true|--frame-end=none"
)

lodos_guest_prepare
"${ADB[@]}" shell input keyevent KEYCODE_WAKEUP >/dev/null 2>&1 || true
# Host-side keeper override: poke user activity so the keeper never dims during the diag.
( while true; do "${ADB[@]}" shell input keyevent KEYCODE_WAKEUP >/dev/null 2>&1 || true; sleep 20; done ) &
POKE=$!
# Host-side sampler: cur_freq (Hz) and gpu_load (%) every 2 s.
( while true; do
    s=$("${ADB[@]}" shell 'cat /sys/class/kgsl/kgsl-3d0/devfreq/cur_freq; cat /sys/class/kgsl/kgsl-3d0/devfreq/gpu_load' 2>/dev/null | tr -d '\r' | tr '\n' ' ')
    echo "$(date +%s) $s" >> "$SAMP"; sleep 2
  done ) &
SAMPLER=$!
trap 'kill $POKE $SAMPLER 2>/dev/null || true' EXIT

RES="$OUT/results.tsv"; : > "$RES"
for v in "${VARIANTS[@]}"; do
  IFS='|' read -r name envs extra <<<"$v"
  t0=$(date +%s)
  set +e
  O=$(guest "cd /tmp && $envs VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lodos_freedreno_icd.json MESA_LOADER_DRIVER_OVERRIDE=zink GALLIUM_DRIVER=zink EGL_PLATFORM=surfaceless timeout 30m $GM_BIN --off-screen -s $SIZE $extra" 2>&1)
  rc=$?
  set -e
  t1=$(date +%s)
  O=${O//$TABLET_SERIAL/<serial>}
  printf '%s\n' "$O" > "$OUT/run-${name//[^A-Za-z0-9=_+-]/_}.txt"
  score=$(sed -n 's/.*glmark2 Score: *\([0-9]*\).*/\1/p' <<<"$O" | tail -1)
  maxfps=$(sed -n 's/.*FPS: \([0-9]*\) .*/\1/p' <<<"$O" | sort -n | tail -1)
  terrain=$(sed -n 's/^\[terrain\].*FPS: \([0-9]*\) .*/\1/p' <<<"$O" | tail -1)
  fr=$(awk -v a="$t0" -v b="$t1" '$1>=a && $1<=b && NF>=3 {f=$2/1000000; g=$3; n++; s+=f; if(n==1||f<mn)mn=f; if(n==1||f>mx)mx=f; gs+=g} END{ if(n) printf "%.0f/%.0f/%.0f (avg/min/max MHz), gpu_load %.0f%%", s/n, mn, mx, gs/n; else printf "n/a"}' "$SAMP")
  echo "$name|${score:-NA}|${maxfps:-NA}|${terrain:-NA}|$fr|rc=$rc" >> "$RES"
  echo "variant $name: score=${score:-NA} max=${maxfps:-NA} terrain=${terrain:-NA} freq=$fr rc=$rc"
done

# Record the table (idempotent: replaces a previous T170 section; it stays the last section).
DOC_TMP=$(mktemp)
awk '/^## perf diag \(T170\)$/{skip=1; next} /^## /{skip=0} !skip' "$DOC" > "$DOC_TMP"
{
  echo
  echo '## perf diag (T170)'
  echo
  echo "glmark2 $GM_BIN, \`-s $SIZE --off-screen\` (default full scene set), screen awake. Renderer: zink over glibc Turnip (as T162)."
  echo 'Per variant: score (glmark2 Score), max scene fps, [terrain] fps, Adreno devfreq cur_freq during the run (\`/sys/class/kgsl/kgsl-3d0/devfreq/cur_freq\`) and gpu_load. rc=124 = 30 min timeout, rc=139 = segfault; NA = no score; a max fps of 10000+ with no sync is not a real measurement.'
  echo
  echo '| variant | score | max scene fps | terrain fps | cur_freq / gpu_load during run | rc |'
  echo '|---|---|---|---|---|---|'
  while IFS='|' read -r name score maxfps terrain fr rc; do
    echo "| $name | ${score} | ${maxfps} | ${terrain} | ${fr} | ${rc} |"
  done < "$RES"
} >> "$DOC_TMP"
mv "$DOC_TMP" "$DOC"
echo "wrote $DOC section"
