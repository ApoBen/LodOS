#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
f=native/lodos-init/src/protocol.rs
[ -f "$f" ] || { echo "protocol.rs yok"; exit 1; }
# sabit baseline: gorev baslangicinda dosyada 6 #[test] vardi (git'ten ALMA)
t=$(grep -c '#\[test\]' "$f")
[ "$t" -ge 9 ] || { echo "en az 9 #[test] gerek, bulundu: $t"; exit 1; }
grep -q 'fn protocol_decode_status_and_isactive' "$f" || { echo "eksik test: protocol_decode_status_and_isactive"; exit 1; }
grep -q 'fn protocol_response_constructors' "$f" || { echo "eksik test: protocol_response_constructors"; exit 1; }
grep -q 'fn protocol_enable_disable_flags' "$f" || { echo "eksik test: protocol_enable_disable_flags"; exit 1; }
# eski kod bozulmamis olmali: test modulunden onceki imzalar yerinde
grep -q 'pub fn decode_request' "$f" || { echo "decode_request imzasi kayip"; exit 1; }
grep -q 'fn encode_decode_roundtrip_all_commands' "$f" || { echo "eski test bozulmus/kayip"; exit 1; }
# tum testler gecmeli (offline)
cargo test --offline -q --manifest-path native/lodos-init/Cargo.toml --lib protocol:: >"${TMPDIR:-/tmp}/T625.test" 2>&1 || { tail -15 "${TMPDIR:-/tmp}/T625.test"; echo FAIL; exit 1; }
grep -q 'test result: ok' "${TMPDIR:-/tmp}/T625.test" || { echo "test result ok yok"; tail -15 "${TMPDIR:-/tmp}/T625.test"; exit 1; }
echo PASS