#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Build static (musl) lodos-ime (feature wl, pure-Rust wayland-client backend) for the glibc proot guest.
# Usage: scripts/build-lodos-ime.sh <x86_64|aarch64>   Out: build/lodos-ime/<arch>/lodos-ime
# Toolchain mirrors scripts/build-init.sh: rustup musl target, rust-lld, crt-static, relocation-model=static.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ARCH="${1:?usage: build-lodos-ime.sh <x86_64|aarch64>}"
case "$ARCH" in
  x86_64|aarch64) ;;
  *) echo "unsupported arch: $ARCH" >&2; exit 2 ;;
esac
[ -f "$ROOT/orch/env.sh" ] && source "$ROOT/orch/env.sh"
case ":$PATH:" in *":$HOME/.cargo/bin:"*) ;; *) export PATH="$HOME/.cargo/bin:$PATH" ;; esac
TARGET="$ARCH-unknown-linux-musl"
rustup target list --installed | grep -qx "$TARGET" || rustup target add "$TARGET"
T_UP="$(echo "$TARGET" | tr 'a-z-' 'A-Z_')"
export "CARGO_TARGET_${T_UP}_LINKER=rust-lld"
export "CARGO_TARGET_${T_UP}_RUSTFLAGS=-C target-feature=+crt-static -C relocation-model=static"
CRATE="$ROOT/native/lodos-ime"
OUT="$ROOT/build/lodos-ime/$ARCH"
mkdir -p "$OUT"
cd "$CRATE"
cargo build --release --locked --features wl --target "$TARGET"
REL="$CRATE/target/$TARGET/release"
install -m 0755 "$REL/lodos-ime" "$OUT/lodos-ime"
file -L "$OUT/lodos-ime" | grep -q 'statically linked' || { echo "not static: $OUT/lodos-ime" >&2; file -L "$OUT/lodos-ime" >&2; exit 1; }
echo "-> $OUT/lodos-ime"
