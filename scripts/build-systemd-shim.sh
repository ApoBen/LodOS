#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Build static aarch64 (musl) systemd-user-shim for the arm64 guest. Out: build/systemd-user-shim-aarch64
# Source: third_party/src/systemd-user-shim (run scripts/fetch-systemctl-shim.sh or clone the pinned commit first).
# Toolchain: rustup aarch64-unknown-linux-musl; linked by rust-lld with self-contained musl crt/libc (no NDK, no sudo).
# Same recipe as scripts/build-init.sh.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
[ -f "$ROOT/orch/env.sh" ] && source "$ROOT/orch/env.sh"
case ":$PATH:" in *":$HOME/.cargo/bin:"*) ;; *) export PATH="$HOME/.cargo/bin:$PATH" ;; esac
TARGET=aarch64-unknown-linux-musl
CRATE="$ROOT/third_party/src/systemd-user-shim"
OUT="$ROOT/build/systemd-user-shim-aarch64"
[ -f "$CRATE/Cargo.toml" ] || { echo "missing source: $CRATE (clone pinned upstream first)" >&2; exit 1; }
grep -rq StartTransientUnit "$CRATE/src" || { echo "patch 0001 not applied in $CRATE" >&2; exit 1; }
rustup target list --installed | grep -qx "$TARGET" || rustup target add "$TARGET"
export CARGO_TARGET_AARCH64_UNKNOWN_LINUX_MUSL_LINKER=rust-lld
export CARGO_TARGET_AARCH64_UNKNOWN_LINUX_MUSL_RUSTFLAGS="-C target-feature=+crt-static -C relocation-model=static"
cd "$CRATE"
cargo build --release --target "$TARGET" --bin systemd-user-shim
mkdir -p "$ROOT/build"
install -m 0755 "target/$TARGET/release/systemd-user-shim" "$OUT"
file -L "$OUT" | grep -q 'statically linked' || { echo "not static: $OUT" >&2; file -L "$OUT" >&2; exit 1; }
echo "-> $OUT"
