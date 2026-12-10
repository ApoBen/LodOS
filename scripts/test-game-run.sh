#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# PC unit test for scripts/guest/lodos-game-run (no compositor, no phone, no /run writes).
# Usage: bash scripts/test-game-run.sh (no args; uses mktemp workdir, cleans up on exit)
# Needs: pc
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUNNER="$ROOT/scripts/guest/lodos-game-run"
[ -x "$RUNNER" ] || { echo "FAIL: $RUNNER not executable" >&2; exit 1; }

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# 1. /bin/true -> rc 0
cat >"$TMP/true.json" <<'JSON'
{
  "name": "true-test",
  "exe": "/bin/true",
  "args": [],
  "env": {"LODOS_TEST_TRUE": "yes"}
}
JSON
if "$RUNNER" "$TMP/true.json"; then
  rc_true=0
else
  rc_true=$?
fi
[ "$rc_true" -eq 0 ] || { echo "FAIL: expected rc=0 for /bin/true, got $rc_true" >&2; exit 1; }
echo "GAME_RUN_TRUE=$rc_true"

# 2. /bin/false -> rc != 0 (and verify exact non-zero exit code propagation)
cat >"$TMP/false.json" <<'JSON'
{
  "exe": "/bin/false"
}
JSON
if "$RUNNER" "$TMP/false.json"; then
  rc_false=0
else
  rc_false=$?
fi
[ "$rc_false" -ne 0 ] || { echo "FAIL: expected rc!=0 for /bin/false, got 0" >&2; exit 1; }

cat >"$TMP/rc42.json" <<'JSON'
{
  "command": ["/bin/sh", "-c", "exit 42"]
}
JSON
if "$RUNNER" "$TMP/rc42.json"; then
  rc_42=0
else
  rc_42=$?
fi
[ "$rc_42" -eq 42 ] || { echo "FAIL: expected rc=42, got $rc_42" >&2; exit 1; }
echo "GAME_RUN_FALSE=$rc_false"

# 3. printf %s| with spaces, single/double quotes, shell metacharacters, via $LODOS_GAME_JSON
PRINTF_BIN=$(command -v printf)
python3 - "$TMP/args.json" "$PRINTF_BIN" <<'PY'
import json, sys
path, printf_bin = sys.argv[1], sys.argv[2]
payload = {
    "exe": printf_bin,
    "args": ["%s|", "hello world", "it's \"quoted\" here", "$HOME `nope` \\back"],
    "env": {"LODOS_ARGS_TEST": "1"},
}
with open(path, "w", encoding="utf-8") as f:
    json.dump(payload, f)
PY
got_args=$(LODOS_GAME_JSON="$TMP/args.json" "$RUNNER")
want_args='hello world|it'\''s "quoted" here|$HOME `nope` \back|'
if [ "$got_args" != "$want_args" ]; then
  echo "FAIL: arg mismatch" >&2
  echo "  want: [$want_args]" >&2
  echo "  got:  [$got_args]" >&2
  exit 1
fi

# 4. env export preservation (spaces + quotes) using 'command' schema
python3 - "$TMP/env.json" <<'PY'
import json, sys
payload = {
    "command": ["/bin/sh", "-c", 'printf "%s|%s" "$LODOS_ENV_A" "$LODOS_ENV_B"'],
    "env": {
        "LODOS_ENV_A": "alpha beta",
        "LODOS_ENV_B": "single'quote and \"double\"",
    },
}
with open(sys.argv[1], "w", encoding="utf-8") as f:
    json.dump(payload, f)
PY
got_env=$("$RUNNER" "$TMP/env.json")
want_env='alpha beta|single'\''quote and "double"'
if [ "$got_env" != "$want_env" ]; then
  echo "FAIL: env mismatch" >&2
  echo "  want: [$want_env]" >&2
  echo "  got:  [$got_env]" >&2
  exit 1
fi

# 5. --x11 placeholder flag logs notice and still executes game
x11_out=$("$RUNNER" --x11 "$TMP/true.json" 2>&1)
grep -q "x11 not implemented" <<<"$x11_out" || { echo "FAIL: --x11 did not log placeholder notice: $x11_out" >&2; exit 1; }

echo "GAME_RUN_ARGS=ok"
