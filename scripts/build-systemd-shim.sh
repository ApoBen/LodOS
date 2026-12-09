#!/usr/bin/env bash
# Build static (musl) systemd-user-shim. ARCH env selects aarch64 (default) or x86_64.
# Usage: ARCH=x86_64 scripts/build-systemd-shim.sh; -> build/systemd-user-shim-<arch>.
# Needs: pc (rustup, musl targets, net for rustup)
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Build static (musl) systemd-user-shim. Default aarch64 (phone guest) -> build/systemd-user-shim-aarch64;
# ARCH=x86_64 -> build/systemd-user-shim-x86_64 (PC guest, T308).
# Source: third_party/src/systemd-user-shim (run scripts/fetch-systemctl-shim.sh or clone the pinned commit first).
# Toolchain: rustup aarch64-unknown-linux-musl; linked by rust-lld with self-contained musl crt/libc (no NDK, no sudo).
# Same recipe as scripts/build-init.sh.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
[ -f "$ROOT/orch/env.sh" ] && source "$ROOT/orch/env.sh"
case ":$PATH:" in *":$HOME/.cargo/bin:"*) ;; *) export PATH="$HOME/.cargo/bin:$PATH" ;; esac
ARCH=${ARCH:-aarch64}
TARGET=$ARCH-unknown-linux-musl
CRATE="$ROOT/third_party/src/systemd-user-shim"
OUT="$ROOT/build/systemd-user-shim-$ARCH"
[ -f "$CRATE/Cargo.toml" ] || { echo "missing source: $CRATE (clone pinned upstream first)" >&2; exit 1; }
grep -rq StartTransientUnit "$CRATE/src" || { echo "patch 0001 not applied in $CRATE" >&2; exit 1; }
rustup target list --installed | grep -qx "$TARGET" || rustup target add "$TARGET"
export CARGO_TARGET_${ARCH^^}_UNKNOWN_LINUX_MUSL_LINKER=rust-lld
export CARGO_TARGET_${ARCH^^}_UNKNOWN_LINUX_MUSL_RUSTFLAGS="-C target-feature=+crt-static -C relocation-model=static"
# (CARGO_TARGET_<ARCH>_... vars: ${ARCH^^} uppercases x86_64 -> X86_64, same as the cargo env name)
cd "$CRATE"
cargo build --release --target "$TARGET" --bin systemd-user-shim
mkdir -p "$ROOT/build"
install -m 0755 "target/$TARGET/release/systemd-user-shim" "$OUT"
file -L "$OUT" | grep -q 'statically linked' || { echo "not static: $OUT" >&2; file -L "$OUT" >&2; exit 1; }
echo "-> $OUT"
