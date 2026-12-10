#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"

# Baseline: 8 test (hardcoded, not from git)
BASELINE=8

# Count tests in main.rs
CURRENT=$(grep -c '#\[test\]' native/lodos-audio-relay/src/main.rs)

if [ "$CURRENT" -lt 10 ]; then
  echo "FAIL: expected 10 tests, found $CURRENT (baseline was $BASELINE)"
  exit 1
fi

# Check that the 2 required test names exist
grep -q 'parse_args_accepts_reversed_and_default_order' native/lodos-audio-relay/src/main.rs || { echo "FAIL: missing test parse_args_accepts_reversed_and_default_order"; exit 1; }
grep -q 'parse_args_missing_one_flag' native/lodos-audio-relay/src/main.rs || { echo "FAIL: missing test parse_args_missing_one_flag"; exit 1; }

# All tests must pass
cargo test --offline -q --manifest-path native/lodos-audio-relay/Cargo.toml || { echo "FAIL: cargo test"; exit 1; }

echo PASS