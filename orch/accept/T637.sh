#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
f=native/lodos-rootfs/src/lib.rs
[ -f "$f" ] || { echo "$f yok"; exit 1; }
# sabit baseline: gorev baslangicinda 11 #[test]
t=$(grep -c '#\[test\]' "$f")
[ "$t" -ge 13 ] || { echo "en az 13 #[test] gerek, bulundu: $t"; exit 1; }
for n in extract_plain_tar_roundtrip_in_tempdir sanitize_rel_path_rejects_empty_and_dot_only; do grep -q "fn $n\b" "$f" || { echo "eksik test: $n"; exit 1; }; done
grep -q 'fn sanitize_accepts_normal_and_dot_components' "$f" || { echo "eski test/kod kayip: sanitize_accepts_normal_and_dot_components"; exit 1; }
o="${TMPDIR:-/tmp}/T637.test"
cargo test --offline -q --manifest-path native/lodos-rootfs/Cargo.toml --lib  >"$o" 2>&1 || { tail -15 "$o"; echo FAIL; exit 1; }
grep -q 'test result: ok' "$o" || { tail -15 "$o"; echo FAIL; exit 1; }
echo PASS
