#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# End-to-end Rust ahb-mock-server <-> C ahb_wsi_client test over AF_UNIX SOCK_SEQPACKET.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

TMP="$(mktemp -d)"
WL_PID=""
cleanup() {
    if [ -n "$WL_PID" ] && kill -0 "$WL_PID" 2>/dev/null; then
        kill "$WL_PID" 2>/dev/null || true
        wait "$WL_PID" 2>/dev/null || true
    fi
    rm -rf "$TMP"
}
trap cleanup EXIT

# Parse arguments
if [ "$1" == "--lodos-wl" ]; then
    MODE="--lodos-wl"
    shift
else
    MODE=""
fi

# Build C client (needed by both modes)
cc -std=c11 -O2 -Wall -Wextra -Werror \
    -Inative/vk-bridge/icd \
    native/vk-bridge/tests/ahb_e2e_client.c \
    native/vk-bridge/icd/ahb_wsi_client.c \
    native/vk-bridge/icd/ahb_wsi_proto.c \
    -o "$TMP/ahb_e2e_client"

if [ "$MODE" == "--lodos-wl" ]; then
    # Lodos-wl mode: real headless lodos-wl binary + C client
    TARGET_DIR="$ROOT/native/lodos-wl/target"
    if [ -n "${CARGO_TARGET_DIR:-}" ]; then
        TARGET_DIR="$CARGO_TARGET_DIR"
    fi
    WL_BIN="$TARGET_DIR/debug/lodos-wl"
    [ -x "$WL_BIN" ] || { echo "missing lodos-wl binary: $WL_BIN" >&2; exit 1; }

    # Build only headless lodos-wl (ahb-mock-server not needed)
    (
        cd "$ROOT/native/lodos-wl"
        cargo build --locked --features headless --bin lodos-wl
    )

    SOCK="$TMP/ahb.sock"
    WL_LOG="$TMP/wl.log"

    export LODOS_AHB_WSI_SOCK="$SOCK"
    "$WL_BIN" "$TMP/wl-0" >"$WL_LOG" 2>&1 &
    WL_PID=$!

    for _ in $(seq 1 100); do
        if [ -S "$SOCK" ]; then
            break
        fi
        if ! kill -0 "$WL_PID" 2>/dev/null; then
            cat "$WL_LOG" >&2 || true
            echo "lodos-wl exited prematurely before socket bind" >&2
            exit 1
        fi
        sleep 0.05
    done
    [ -S "$SOCK" ] || { echo "timed out waiting for socket $SOCK" >&2; exit 1; }

    CLI_OUT="$("$TMP/ahb_e2e_client" "$SOCK")"
    grep -q '^E2E_CLIENT OK frames=' <<<"$CLI_OUT" || {
        echo "unexpected client output: $CLI_OUT" >&2
        exit 1
    }

    grep -q '^AHB_WSI_LISTEN ' "$WL_LOG" || {
        echo "missing AHB_WSI_LISTEN in wl.log" >&2
        cat "$WL_LOG" >&2
        exit 1
    }

    CONN_COUNT=$(grep -c '^AHB_WSI_CONN n=' "$WL_LOG" || true)
    if [ "$CONN_COUNT" -ne 1 ]; then
        echo "expected 1 AHB_WSI_CONN line, got $CONN_COUNT" >&2
        cat "$WL_LOG" >&2
        exit 1
    fi

    wait "$WL_PID" || {
        cat "$WL_LOG" >&2 || true
        exit 1
    }
    WL_PID=""

    echo "AHB_WSI_E2E_LODOSWL OK"
else
    # ahb-mock-server mode (default, unchanged)
    (
        cd "$ROOT/native/lodos-wl"
        cargo build --locked --bin ahb-mock-server
    )

    TARGET_DIR="$ROOT/native/lodos-wl/target"
    if [ -n "${CARGO_TARGET_DIR:-}" ]; then
        TARGET_DIR="$CARGO_TARGET_DIR"
    fi
    SERVER_BIN="$TARGET_DIR/debug/ahb-mock-server"
    [ -x "$SERVER_BIN" ] || { echo "missing server binary: $SERVER_BIN" >&2; exit 1; }

    cc -std=c11 -O2 -Wall -Wextra -Werror \
        -Inative/vk-bridge/icd \
        native/vk-bridge/tests/ahb_e2e_client.c \
        native/vk-bridge/icd/ahb_wsi_client.c \
        native/vk-bridge/icd/ahb_wsi_proto.c \
        -o "$TMP/ahb_e2e_client"

    SOCK="$TMP/ahb-e2e.sock"
    SRV_LOG="$TMP/server.log"

    "$SERVER_BIN" "$SOCK" --max-presents 9 >"$SRV_LOG" 2>"$TMP/server.err" &
    SRV_PID=$!

    for _ in $(seq 1 100); do
        if [ -S "$SOCK" ]; then
            break
        fi
        if ! kill -0 "$SRV_PID" 2>/dev/null; then
            cat "$TMP/server.err" >&2 || true
            echo "server exited prematurely before socket bind" >&2
            exit 1
        fi
        sleep 0.05
    done
    [ -S "$SOCK" ] || { echo "timed out waiting for socket $SOCK" >&2; exit 1; }

    CLI_OUT="$("$TMP/ahb_e2e_client" "$SOCK")"
    grep -q '^E2E_CLIENT OK frames=9$' <<<"$CLI_OUT" || {
        echo "unexpected client output: $CLI_OUT" >&2
        exit 1
    }

    wait "$SRV_PID" || {
        cat "$TMP/server.err" >&2 || true
        exit 1
    }
    SRV_PID=""

    COUNT="$(grep -c '^PRESENTED ' "$SRV_LOG" || true)"
    if [ "$COUNT" -ne 9 ]; then
        echo "expected 9 PRESENTED lines, got $COUNT" >&2
        cat "$SRV_LOG" >&2
        exit 1
    fi

    for f in $(seq 0 8); do
        slot=$((f % 3))
        byte_hex="$(printf '%02x' $((0xA0 + f)))"
        head_hex=""
        for _ in $(seq 1 16); do
            head_hex="${head_hex}${byte_hex}"
        done
        expected="PRESENTED slot=${slot} head=${head_hex}"
        if ! grep -qx "$expected" "$SRV_LOG"; then
            echo "missing expected line: $expected" >&2
            cat "$SRV_LOG" >&2
            exit 1
        fi
    done

    echo "AHB_E2E OK"
fi
