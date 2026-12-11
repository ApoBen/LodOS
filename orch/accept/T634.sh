#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
f=native/lodos-ime/src/text.rs
[ -f "$f" ] || { echo "$f yok"; exit 1; }
# sabit baseline: gorev baslangicinda 5 #[test]
t=$(grep -c '#\[test\]' "$f")
[ "$t" -ge 7 ] || { echo "en az 7 #[test] gerek, bulundu: $t"; exit 1; }
for n in text_four_byte_emoji_span text_offsets_past_end; do grep -q "fn $n\b" "$f" || { echo "eksik test: $n"; exit 1; }; done
grep -q 'fn span_ascii' "$f" || { echo "eski test/kod kayip: span_ascii"; exit 1; }
o="${TMPDIR:-/tmp}/T634.test"
cargo test --offline -q --manifest-path native/lodos-ime/Cargo.toml --lib text:: >"$o" 2>&1 || { tail -15 "$o"; echo FAIL; exit 1; }
grep -q 'test result: ok' "$o" || { tail -15 "$o"; echo FAIL; exit 1; }
echo PASS
