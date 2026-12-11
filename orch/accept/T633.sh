#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
f=native/lodos-wine-launcher/src/lib.rs
[ -f "$f" ] || { echo "$f yok"; exit 1; }
# sabit baseline: gorev baslangicinda 4 #[test]
t=$(grep -c '#\[test\]' "$f")
[ "$t" -ge 6 ] || { echo "en az 6 #[test] gerek, bulundu: $t"; exit 1; }
for n in wl_build_am_cmd_multiple_args_order wl_build_am_cmd_unicode_and_newline; do grep -q "fn $n\b" "$f" || { echo "eksik test: $n"; exit 1; }; done
grep -q 'fn build_am_cmd_simple' "$f" || { echo "eski test/kod kayip: build_am_cmd_simple"; exit 1; }
o="${TMPDIR:-/tmp}/T633.test"
cargo test --offline -q --manifest-path native/lodos-wine-launcher/Cargo.toml --lib  >"$o" 2>&1 || { tail -15 "$o"; echo FAIL; exit 1; }
grep -q 'test result: ok' "$o" || { tail -15 "$o"; echo FAIL; exit 1; }
echo PASS
