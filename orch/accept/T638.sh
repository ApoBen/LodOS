#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
f=native/lodos-init/src/log.rs
[ -f "$f" ] || { echo "$f yok"; exit 1; }
# sabit baseline: gorev baslangicinda 8 #[test]
t=$(grep -c '#\[test\]' "$f")
[ "$t" -ge 10 ] || { echo "en az 10 #[test] gerek, bulundu: $t"; exit 1; }
for n in log_multiline_message_kept log_levels_interleave_in_order; do grep -q "fn $n\b" "$f" || { echo "eksik test: $n"; exit 1; }; done
grep -q 'fn info_writes_info_level' "$f" || { echo "eski test/kod kayip: info_writes_info_level"; exit 1; }
o="${TMPDIR:-/tmp}/T638.test"
cargo test --offline -q --manifest-path native/lodos-init/Cargo.toml --lib log:: >"$o" 2>&1 || { tail -15 "$o"; echo FAIL; exit 1; }
grep -q 'test result: ok' "$o" || { tail -15 "$o"; echo FAIL; exit 1; }
echo PASS
