#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Pure-PC self-test suite (no phone, tablet, GPU, or network required).
# Prints [PASS] / [FAIL] / [SKIP] per check and final `SELFTEST pass=<n> fail=<n> skip=<n>`.
# Usage: scripts/selftest.sh (no args; runs every pure-PC check)
# Needs: pc
set -uo pipefail
export LC_ALL=C

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$ROOT" || exit 1

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

pass=0
fail=0
skip=0

record_pass() {
    printf '[PASS] %s\n' "$1"
    pass=$((pass + 1))
}

record_fail() {
    printf '[FAIL] %s: %s\n' "$1" "$2"
    fail=$((fail + 1))
}

record_skip() {
    printf '[SKIP] %s (%s)\n' "$1" "$2"
    skip=$((skip + 1))
}

run_check() {
    local name=$1
    shift
    local out
    if out=$("$@" 2>&1); then
        record_pass "$name"
    else
        local tail_msg
        tail_msg=$(printf '%s\n' "$out" | tail -n 10 | tr '\n' ' ')
        record_fail "$name" "$tail_msg"
    fi
}

# 1. bash -n across all scripts/**/*.sh (tracked + scripts/*.sh)
check_bash_syntax() {
    local f bad=0
    while IFS= read -r f; do
        [ -f "$f" ] || continue
        if ! bash -n "$f" 2>&1; then
            echo "syntax error: $f"
            bad=1
        fi
    done < <(git ls-files 'scripts/*.sh' 'scripts/**/*.sh')
    return "$bad"
}
run_check "bash-syntax" check_bash_syntax

# 2. python3 -m py_compile across all tracked *.py (skip orch/)
check_py_compile() {
    local py_files=() f
    while IFS= read -r f; do
        [ -f "$f" ] || continue
        py_files+=("$f")
    done < <(git ls-files '*.py' | grep -v '^orch/')
    [ "${#py_files[@]}" -gt 0 ] || return 1
    PYTHONPYCACHEPREFIX="$TMP/pycache" python3 -m py_compile "${py_files[@]}"
}
run_check "py_compile" check_py_compile

# 3. Third-party patch documentation checks
if [ -f scripts/check-patches.sh ]; then
    run_check "check-patches" bash scripts/check-patches.sh
else
    record_skip "check-patches" "scripts/check-patches.sh missing"
fi

if [ -f scripts/check-patch-docs.py ]; then
    run_check "check-patch-docs" python3 -I scripts/check-patch-docs.py .
else
    record_skip "check-patch-docs" "scripts/check-patch-docs.py missing"
fi

# 4. vk-gap.py synthetic and Mali dump checks
check_vk_gap_synthetic() {
    local syn="$TMP/vk-syn.json" out
    python3 -I - "$syn" <<'PY'
import json, sys
r = json.load(open("data/vk-requirements/dxvk-2.7.1.json"))
json.dump({"synthetic_all": True, "extensions": r["extensions_required"], "features": r["features_required"]}, open(sys.argv[1], "w"))
PY
    out=$(python3 -I tools/vk-gap.py "$syn" data/vk-requirements/dxvk-2.7.1.json)
    grep -qE '^VERDICT dxvk-2\.7\.1 init=yes missing=0 unknown=0$' <<<"$out"
}
run_check "vk-gap-synthetic" check_vk_gap_synthetic

check_vk_gap_mali() {
    local out
    out=$(python3 -I tools/vk-gap.py docs/research/mali-g720-vk.json data/vk-requirements/dxvk-2.7.1.json data/vk-requirements/vkd3d-proton-3.1.json)
    grep -qE '^VERDICT dxvk-2\.7\.1 init=(yes|no) missing=[0-9]+' <<<"$out" &&
        grep -qE '^VERDICT vkd3d-proton-3\.1 init=(yes|no) missing=[0-9]+' <<<"$out"
}
run_check "vk-gap-mali" check_vk_gap_mali

# 5. license-audit.py (if present)
if [ -f tools/license-audit.py ]; then
    check_license_audit() {
        local out
        if ! out=$(python3 -I tools/license-audit.py . 2>&1); then
            printf '%s\n' "$out"
            return 1
        fi
        if ! grep -qE '^SUMMARY files=[0-9]+ .* incompat=0$' <<<"$out"; then
            printf '%s\n' "$out"
            return 1
        fi
    }
    run_check "license-audit" check_license_audit
else
    record_skip "license-audit" "tools/license-audit.py absent"
fi

# 6. pe-chpe.py synthetic PE32+ + non-PE check
check_pe_chpe() {
    local bad_f="$TMP/not-pe.bin" pe_f="$TMP/mini-chpe.dll" rc=0 out
    printf 'not a pe\n' > "$bad_f"
    python3 -I tools/pe-chpe.py "$bad_f" >/dev/null 2>&1 && return 1 || rc=$?
    [ "$rc" -eq 2 ] || return 1
    python3 -I - "$pe_f" <<'PY'
import struct, sys
buf = bytearray(0x400)
buf[0:2] = b"MZ"
struct.pack_into("<I", buf, 0x3C, 0x80)
buf[0x80:0x84] = b"PE\0\0"
struct.pack_into("<HHIIIHH", buf, 0x84, 0x8664, 1, 0, 0, 0, 0xF0, 0x2022)
opt = 0x98
struct.pack_into("<H", buf, opt, 0x20B)
struct.pack_into("<Q", buf, opt + 24, 0x140000000)
struct.pack_into("<I", buf, opt + 108, 16)
struct.pack_into("<II", buf, opt + 112 + 8 * 10, 0x1000, 0xD0)
sec = opt + 0xF0
struct.pack_into("<8sIIII", buf, sec, b".rdata\0\0", 0x200, 0x1000, 0x200, 0x200)
struct.pack_into("<I", buf, 0x200, 0xD0)
struct.pack_into("<Q", buf, 0x200 + 0xC8, 0x140000000 + 0x1100)
open(sys.argv[1], "wb").write(buf)
PY
    out=$(python3 -I tools/pe-chpe.py "$pe_f")
    grep -q 'machine=0x8664 .* arm64ec=yes$' <<<"$out"
}
run_check "pe-chpe" check_pe_chpe

# 7. Device report parser & privacy filter tests
if [ -f tools/test_device_report.py ] && [ -f tools/device-report.py ]; then
    check_device_report() {
        python3 -I tools/test_device_report.py &&
            python3 -I tools/device-report.py tests/fixtures/device-info/02-mali-g720-phone.txt --markdown | grep -q '^|'
    }
    run_check "device-report" check_device_report
else
    record_skip "device-report" "tools/device-report.py absent"
fi

# 8. Pure-PC C unit tests (gcc, no GPU/device)
if command -v gcc >/dev/null 2>&1; then
    check_vkb_transport() {
        gcc -std=c11 -O2 -Wall -Wextra -Werror \
            native/vk-bridge/transport/ring.c \
            native/vk-bridge/transport/sock.c \
            native/vk-bridge/test/transport_test.c \
            -o "$TMP/transport_test" && "$TMP/transport_test"
    }
    run_check "vk-bridge-transport" check_vkb_transport

    check_fg_flow() {
        gcc -std=c11 -O2 -Wall -Wextra -Wpedantic \
            native/lodos-fg/flow/flow_ref.c \
            native/lodos-fg/flow/mid_ref.c \
            native/lodos-fg/flow/test_flow.c \
            -lm -o "$TMP/test_flow" && "$TMP/test_flow"
    }
    run_check "lodos-fg-flow" check_fg_flow

    check_fg_mid() {
        gcc -std=c11 -O2 -Wall -Wextra -Wpedantic \
            native/lodos-fg/flow/flow_ref.c \
            native/lodos-fg/flow/mid_ref.c \
            native/lodos-fg/flow/test_mid.c \
            -lm -o "$TMP/test_mid" && "$TMP/test_mid"
    }
    run_check "lodos-fg-mid" check_fg_mid
    check_ahb_wsi_proto() {
        cc -std=c11 -O2 -Wall -Wextra -Werror \
            -Inative/vk-bridge/icd \
            native/vk-bridge/tests/test_ahb_wsi_proto.c \
            native/vk-bridge/icd/ahb_wsi_proto.c \
            -o "$TMP/test_ahb_wsi_proto" && "$TMP/test_ahb_wsi_proto"
    }
    run_check "ahb_wsi_proto" check_ahb_wsi_proto

    check_ahb_wsi_client() {
        cc -std=c11 -O2 -Wall -Wextra -Werror -pthread \
            -Inative/vk-bridge/icd \
            native/vk-bridge/tests/test_ahb_wsi_client.c \
            native/vk-bridge/icd/ahb_wsi_client.c \
            native/vk-bridge/icd/ahb_wsi_proto.c \
            -o "$TMP/test_ahb_wsi_client" && "$TMP/test_ahb_wsi_client"
    }
    run_check "ahb_wsi_client" check_ahb_wsi_client

    check_ahb_wsi_select() {
        cc -std=c11 -O2 -Wall -Wextra -Werror -pthread \
            -Inative/vk-bridge/icd \
            native/vk-bridge/tests/test_ahb_wsi_select.c \
            native/vk-bridge/icd/ahb_wsi_select.c \
            native/vk-bridge/icd/ahb_wsi_client.c \
            native/vk-bridge/icd/ahb_wsi_proto.c \
            -o "$TMP/test_ahb_wsi_select" && "$TMP/test_ahb_wsi_select"
    }
    run_check "ahb_wsi_select" check_ahb_wsi_select

    check_wsi_ahb_swap() {
        cc -std=c11 -O2 -Wall -Wextra -Werror -pthread \
            -Inative/vk-bridge/icd \
            native/vk-bridge/tests/test_wsi_ahb_swap.c \
            native/vk-bridge/icd/wsi_ahb_swap.c \
            native/vk-bridge/icd/ahb_wsi_select.c \
            native/vk-bridge/icd/ahb_wsi_client.c \
            native/vk-bridge/icd/ahb_wsi_proto.c \
            -o "$TMP/test_wsi_ahb_swap" && "$TMP/test_wsi_ahb_swap"
    }
    run_check "wsi_ahb_swap" check_wsi_ahb_swap
else
    record_skip "vk-bridge-transport" "gcc not installed"
    record_skip "lodos-fg-flow" "gcc not installed"
    record_skip "lodos-fg-mid" "gcc not installed"
    record_skip "ahb_wsi_proto" "gcc not installed"
    record_skip "ahb_wsi_client" "gcc not installed"
    record_skip "ahb_wsi_select" "gcc not installed"
    record_skip "wsi_ahb_swap" "gcc not installed"
fi

# 7b. Frame timing analyzer tests (pure Python stdlib)
if [ -f tools/test_frame_stats.py ] && [ -f tools/frame-stats.py ]; then
    run_check "frame-stats" python3 -I tools/test_frame_stats.py
else
    record_skip "frame-stats" "tools/frame-stats.py absent"
fi

# 7c. Documentation link checker (pure Python stdlib)
if [ -f tools/test_check_doc_links.py ] && [ -f tools/check-doc-links.py ]; then
    check_doc_links() {
        python3 -I tools/test_check_doc_links.py &&
            python3 -I tools/check-doc-links.py .
    }
    run_check "check-doc-links" check_doc_links
else
    record_skip "check-doc-links" "tools/check-doc-links.py absent"
fi

# 7d. Android strings completeness & format checker (pure Python stdlib)
if [ -f tools/test_check_strings.py ] && [ -f tools/check-strings.py ]; then
    check_strings() {
        python3 -I tools/test_check_strings.py &&
            python3 -I tools/check-strings.py android/app/src/main/res
    }
    run_check "check-strings" check_strings
else
    # T496: tools/ variant absent; fall back to scripts/check-strings.py
    if [ -f scripts/check-strings.py ]; then
        run_check "check-strings" python3 -I scripts/check-strings.py
    else
        record_skip "check-strings" "no check-strings script present"
    fi
fi

# 8. Cross-language Rust <-> C AHB-WSI E2E test (needs cargo + cc)
if command -v cargo >/dev/null 2>&1 && command -v cc >/dev/null 2>&1; then
    run_check "ahb-e2e" bash scripts/ahb-e2e-test.sh
else
    record_skip "ahb-e2e" "cargo or cc not installed"
fi

# 9. gamecenter & sudo-shim Python unittest suites (pure PC)
run_check "gamecenter" python3 -I -m unittest discover -s guest/gamecenter -p "test_*.py"
if [ -d tests/gamecenter ]; then
    run_check "gamecenter-tests" python3 -m unittest discover -s tests/gamecenter
else
    record_skip "gamecenter-tests" "tests/gamecenter missing"
fi
if [ -d tests/sudo ]; then
    run_check "sudo-shim-tests" python3 -m unittest discover -s tests/sudo
else
    record_skip "sudo-shim-tests" "tests/sudo missing"
fi

# 10. Rust host test suite via scripts/ci-native.sh (needs cargo)
if command -v cargo >/dev/null 2>&1; then
    run_check "ci-native" bash scripts/ci-native.sh
else
    record_skip "ci-native" "cargo not installed"
fi

printf 'SELFTEST pass=%d fail=%d skip=%d\n' "$pass" "$fail" "$skip"
[ "$fail" -eq 0 ]
