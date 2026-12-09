#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T178: AHardwareBuffer -> GL texture import self-test on the tablet (Adreno, Android EGL).
# Builds native/lodos-wl bin `ahb-selftest` (feature ahb-import) for arm64, pushes it to
# /data/local/tmp/lodos/ and runs it as the adb shell user. Prints the binary's output;
# the last line matching AHB_IMPORT_OK px=R,G,B,A is the result.
# Usage: TABLET_SERIAL=<tablet-serial> scripts/tablet-ahb-selftest.sh
# Needs: phone (tablet), pc (cargo-ndk build)
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/orch/env.sh"
: "${TABLET_SERIAL:?TABLET_SERIAL must be set (never the phone serial)}"
CRATE="$ROOT/native/lodos-wl"
REMOTE=/data/local/tmp/lodos/ahb-selftest
ADB=(adb -s "$TABLET_SERIAL")

cd "$CRATE"
cargo ndk -t arm64-v8a -P 29 build --release --features ahb-import --bin ahb-selftest
BIN="$CRATE/target/aarch64-linux-android/release/ahb-selftest"
[ -f "$BIN" ] || { echo "missing $BIN" >&2; exit 1; }

"${ADB[@]}" shell "mkdir -p /data/local/tmp/lodos" >/dev/null
"${ADB[@]}" push "$BIN" "$REMOTE" >/dev/null
"${ADB[@]}" shell "chmod 755 $REMOTE"
O=$("${ADB[@]}" shell "$REMOTE" 2>&1 | tr -d '\r') || true
O=${O//$TABLET_SERIAL/<serial>}
echo "$O"
grep -q '^AHB_IMPORT_OK ' <<<"$O" || { echo "ahb-selftest: no AHB_IMPORT_OK" >&2; exit 1; }
