#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
f=native/lodos-ime/src/proto.rs
[ -f "$f" ] || { echo "$f yok"; exit 1; }
# sabit baseline: gorev baslangicinda 8 #[test]
t=$(grep -c '#\[test\]' "$f")
[ "$t" -ge 10 ] || { echo "en az 10 #[test] gerek, bulundu: $t"; exit 1; }
for n in proto_key_name_parse_roundtrip_all proto_purpose_name_parse_roundtrip_all; do grep -q "fn $n\b" "$f" || { echo "eksik test: $n"; exit 1; }; done
grep -q 'fn commit_unicode_roundtrip' "$f" || { echo "eski test/kod kayip: commit_unicode_roundtrip"; exit 1; }
o="${TMPDIR:-/tmp}/T635.test"
cargo test --offline -q --manifest-path native/lodos-ime/Cargo.toml --lib proto:: >"$o" 2>&1 || { tail -15 "$o"; echo FAIL; exit 1; }
grep -q 'test result: ok' "$o" || { tail -15 "$o"; echo FAIL; exit 1; }
echo PASS
