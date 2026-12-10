#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Local validation for the T386 glmark2 stall-capture snippet in scripts/phone-gpu-client.sh.
# Usage: bash scripts/test-stall-capture.sh (no args; extracts gm() into a temp dir and runs it with a fake glmark2)
# Needs: pc
set -euo pipefail
export LC_ALL=C

cd "$(git rev-parse --show-toplevel)"
S=scripts/phone-gpu-client.sh
bash -n "$S"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# Extract gm() directly from the client heredoc in phone-gpu-client.sh.
sed -n '/^gm() {/,/^}/p' "$S" > "$TMP/gm.sh"
[ -s "$TMP/gm.sh" ] || { echo "failed to extract gm() from $S" >&2; exit 1; }
sh -n "$TMP/gm.sh"

mkdir -p "$TMP/bin"
cat > "$TMP/bin/glmark2-es2-wayland" <<'EOF'
#!/bin/sh
echo "$$" > "$T316_TMP/expected_pid"
echo "FAKE_GLMARK_START"
exec sleep 60
EOF
chmod +x "$TMP/bin/glmark2-es2-wayland"

t0=$(date +%s)
PATH="$TMP/bin:$PATH" T316_TMP="$TMP" GLMARK_BENCH="fake" \
  sh -c '. "$1"; gm TEST' _ "$TMP/gm.sh" >"$TMP/out.log"
elapsed=$(( $(date +%s) - t0 ))

stall="$TMP/stall_TEST.txt"
[ -s "$stall" ] || { echo "missing or empty $stall" >&2; exit 1; }
[ "$(wc -l < "$stall")" -ge 1 ] || { echo "no lines in $stall" >&2; exit 1; }

expected_pid=$(cat "$TMP/expected_pid")
grep -qE "^${expected_pid} [^ ]+ .+" "$stall" || {
  echo "expected sleep pid $expected_pid with wchan/syscall in $stall:" >&2
  cat "$stall" >&2
  exit 1
}
! kill -0 "$expected_pid" 2>/dev/null || { echo "fake client $expected_pid still alive" >&2; exit 1; }
[ "$elapsed" -lt 55 ] || { echo "bounded run took too long: ${elapsed}s" >&2; exit 1; }
grep -q '^T316_DMABUFREQ_TEST=0$' "$TMP/out.log" || { echo "missing T316_DMABUFREQ_TEST=0" >&2; exit 1; }
grep -q '^T316_GLMARK_TEST FAKE_GLMARK_START$' "$TMP/out.log" || { echo "missing T316_GLMARK_TEST line" >&2; exit 1; }
[ -s "$TMP/wl_TEST.log" ] || { echo "missing wl_TEST.log" >&2; exit 1; }

echo "elapsed=${elapsed}s expected_pid=${expected_pid}"
cat "$stall"
echo "PASS"
