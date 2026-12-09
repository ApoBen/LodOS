#!/usr/bin/env bash
# Host-only Rust health check: cargo test + clippy -D warnings for every native/<crate> with a Cargo.toml.
# Usage: scripts/native-health.sh (no args)
# Needs: pc (cargo)
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Host-only Rust health check: cargo test + clippy -D warnings for every
# native/<crate> that has a Cargo.toml. Prints OK/FAIL/SKIP <crate> per crate;
# exits 1 if any FAIL.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
ROOT="$(pwd)"
export CARGO_TARGET_DIR="$ROOT/build/ci-target"

command -v cargo >/dev/null || { echo "cargo not found" >&2; exit 1; }

# Crates that need the Android target or special libs go here with a reason.
declare -A SKIP_REASON=()

fail=0
for manifest in "$ROOT"/native/*/Cargo.toml; do
    [ -f "$manifest" ] || continue
    name="$(basename "$(dirname "$manifest")")"
    if [ -n "${SKIP_REASON[$name]:-}" ]; then
        echo "SKIP $name reason=${SKIP_REASON[$name]}"
        continue
    fi
    if out=$(cd "$ROOT/native/$name" && cargo test --locked 2>&1 \
            && cargo clippy --locked --all-targets -- -D warnings 2>&1); then
        echo "OK $name"
    else
        echo "FAIL $name"
        printf '%s\n' "$out" | tail -40 >&2
        fail=1
    fi
done

exit "$fail"
