#!/bin/bash
cd "$(git rev-parse --show-toplevel)"
f=native/lodos-ime/src/keys.rs
[ -f "$f" ] || { echo "keys.rs missing"; exit 1; }
# 2 new test fns beyond the 3 pre-existing ones
n=$(git show HEAD:$f | grep -c '#\[test\]')
m=$(grep -c '#\[test\]' "$f")
[ "$m" -ge $((n+2)) ] || { echo "expected >=$((n+2)) #[test], found $m"; exit 1; }
# no non-test code changes outside the tests module (crude: diff only in file, tests added)
grep -q 'keys_xkb_keycodes_are_evdev_plus_8\|keys_symbols_section_has_all_keys\|fn keys_' "$f" || { echo "no new key tests"; exit 1; }
source orch/env.sh 2>/dev/null
(cargo test --manifest-path native/lodos-ime/Cargo.toml --lib keys:: >/dev/null 2>&1) || { echo "cargo test keys:: fail"; exit 1; }
echo PASS