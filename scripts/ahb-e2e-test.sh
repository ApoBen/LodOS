#!/usr/bin/env bash
# End-to-end Rust ahb-mock-server <-> C ahb_wsi_client test over AF_UNIX SOCK_SEQPACKET.
# Usage: scripts/ahb-e2e-test.sh [--lodos-wl]; no args = mock server, --lodos-wl = real headless lodos-wl.
# Needs: pc (cc, cargo)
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
if [ "${1:-}" == "--lodos-wl" ]; then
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

    # Build only headless lodos-wl; no mock server involved in this mode.
    (
        cd "$ROOT/native/lodos-wl"
        cargo build --locked --features headless --bin lodos-wl
    )

    SOCK="$TMP/ahb.sock"
    WL_LOG="$TMP/wl.log"

    export LODOS_AHB_WSI_SOCK="$SOCK"
    # T258: enable pixel mode in the C client
    export LODOS_E2E_PIXEL=1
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

    # lodos-wl keeps running (event loop); stop it now that the session is done.
    kill "$WL_PID" 2>/dev/null || true
    wait "$WL_PID" 2>/dev/null || true
    WL_PID=""

    # T258: compare guest-side pixel checksum with host-side AHB_WSI_SUM.
    GUEST_LINE="$(printf '%s\n' "$CLI_OUT" | grep -m1 '^GUEST_SUM slot=' || true)"
    if [ -z "$GUEST_LINE" ]; then
        echo "missing GUEST_SUM in client output: $CLI_OUT" >&2
        exit 1
    fi
    GUEST_SLOT="$(printf '%s\n' "$GUEST_LINE" | sed -E 's/^GUEST_SUM slot=([0-9]+) sum=.*/\1/')"
    GUEST_SUM="$(printf '%s\n' "$GUEST_LINE" | sed -E 's/^GUEST_SUM slot=[0-9]+ sum=([0-9a-f]{16})/\1/')"

    HOST_LINE="$(grep -m1 "^AHB_WSI_SUM slot=${GUEST_SLOT} sum=" "$WL_LOG" || true)"
    if [ -z "$HOST_LINE" ]; then
        echo "missing AHB_WSI_SUM slot=${GUEST_SLOT} in host log" >&2
        echo "GUEST_SUM: $GUEST_LINE" >&2
        cat "$WL_LOG" >&2
        exit 1
    fi
    HOST_SUM="$(printf '%s\n' "$HOST_LINE" | sed -E 's/^AHB_WSI_SUM slot=[0-9]+ sum=([0-9a-f]{16})/\1/')"

    if [ "$GUEST_SUM" != "$HOST_SUM" ]; then
        echo "GUEST_SUM: $GUEST_LINE" >&2
        echo "AHB_WSI_SUM: $HOST_LINE" >&2
        echo "pixel checksum mismatch" >&2
        exit 1
    fi

    echo "AHB_WSI_PIXELS_MATCH sum=$GUEST_SUM"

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
    grep -q 'E2E_CLIENT OK frames=9' <<<"$CLI_OUT" || {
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
