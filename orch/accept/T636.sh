#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
f=native/lodos-init/src/graph.rs
[ -f "$f" ] || { echo "$f yok"; exit 1; }
# sabit baseline: gorev baslangicinda 10 #[test]
t=$(grep -c '#\[test\]' "$f")
[ "$t" -ge 12 ] || { echo "en az 12 #[test] gerek, bulundu: $t"; exit 1; }
for n in graph_diamond_dependency_order graph_wants_orders_like_requires; do grep -q "fn $n\b" "$f" || { echo "eksik test: $n"; exit 1; }; done
grep -q 'fn topo_sort_respects_after_and_requires' "$f" || { echo "eski test/kod kayip: topo_sort_respects_after_and_requires"; exit 1; }
o="${TMPDIR:-/tmp}/T636.test"
cargo test --offline -q --manifest-path native/lodos-init/Cargo.toml --lib graph:: >"$o" 2>&1 || { tail -15 "$o"; echo FAIL; exit 1; }
grep -q 'test result: ok' "$o" || { tail -15 "$o"; echo FAIL; exit 1; }
echo PASS
