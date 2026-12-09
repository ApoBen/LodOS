#!/usr/bin/env bash
# Host-only native test lane: cargo test a fixed set of crates; prints CRATE <name> PASS|FAIL lines.
# Usage: scripts/ci-native.sh (no args)
# Needs: pc (cargo); no GPU, display, adb or gradle
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Host-only native test lane: no GPU, display, adb or gradle needed.
# Prints one "CRATE <name> PASS|FAIL tests=<n>" line per crate, then
# "CI-NATIVE PASS" only when every crate passed.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$(pwd)"
export CARGO_TARGET_DIR="$ROOT/build/ci-target"

command -v cargo >/dev/null || { echo "cargo not found" >&2; exit 1; }

fail=0

# name:extra-cargo-args
crates=(
    "lodos-init:"
    "lodos-rootfs:"
    "lodos-audio:"
    "lodos-audio-relay:"
    "lodos-wl:--features headless"
    "lodos-ime:"
)

for spec in "${crates[@]}"; do
    name="${spec%%:*}"
    args="${spec#*:}"
    if out=$(cd "$ROOT/native/$name" && cargo test --locked $args 2>&1); then
        status=PASS
    else
        status=FAIL
        fail=1
        printf '%s\n' "$out" | tail -40 >&2
    fi
    # awk (not grep): under pipefail a failing build with no "test result:"
    # line must still print its CRATE FAIL below, not abort the whole lane.
    tests=$(awk '/^test result:/{s+=$4} END{print s+0}' <<<"$out")
    echo "CRATE $name $status tests=$tests"
done

# vk-bridge desc-template test needs generated Vulkan headers and the
# Vulkan-Headers checkout (third_party/src, gitignored), so SKIP when absent.
VKH="$ROOT/third_party/src/Vulkan-Headers/registry/vk.xml"
if [ ! -f "$VKH" ]; then
    echo "SKIP vk-bridge reason=third_party/src/Vulkan-Headers missing"
elif ! command -v python3 >/dev/null; then
    echo "SKIP vk-bridge reason=python3 missing"
elif out=$(bash "$ROOT/native/vk-bridge/test/desc_template_test.sh" 2>&1); then
    echo "CRATE vk-bridge-desc PASS tests=1"
else
    echo "CRATE vk-bridge-desc FAIL tests=0"
    printf '%s\n' "$out" | tail -40 >&2
    fail=1
fi

if [ "$fail" -eq 0 ]; then
    echo "CI-NATIVE PASS"
else
    echo "CI-NATIVE FAIL"
    exit 1
fi
