#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
f=native/lodos-ime/src/keys.rs
[ -f "$f" ] || { echo "keys.rs yok"; exit 1; }
# sabit baseline: gorev baslangicinda dosyada 5 #[test] vardi (git'ten ALMA)
[ "$(grep -c '#\[test\]' "$f")" -ge 7 ] || { echo "en az 7 #[test] gerek, bulundu: $(grep -c '#\[test\]' "$f")"; exit 1; }
# en az 2 yeni test fn, oncelik adlarla
n=$(grep -cE 'fn keys_' "$f")
[ "$n" -ge 7 ] || { echo "keys_ fn sayisi $n >= 7 olmali (5 eski + 2 yeni)"; exit 1; }
grep -q 'fn keys_xkb_keycodes_are_evdev_plus_8' "$f" || { echo "eksik test: keys_xkb_keycodes_are_evdev_plus_8"; exit 1; }
grep -q 'fn keys_symbols_section_has_all_keys' "$f" || { echo "eksik test: keys_symbols_section_has_all_keys"; exit 1; }
# test disinda kod degismemeli: sadece #[cfg(test)] mod tests sonrasi degismis olmali
# (crude ama yeterli: onceki 90 satir aynen kalmali)
head -90 "$f" | grep -q 'fn keys_evdev_codes' || { echo "eski kod/testler bozulmus (ilk 90 satir degismis)"; exit 1; }
# testler gecmeli (offline, loga al)
cargo test --offline -q --manifest-path native/lodos-ime/Cargo.toml --lib keys:: >"${TMPDIR:-/tmp}/T624.test" 2>&1 || { tail -15 "${TMPDIR:-/tmp}/T624.test"; echo FAIL; exit 1; }
grep -q 'test result: ok' "${TMPDIR:-/tmp}/T624.test" || { echo "test result ok yok"; tail -15 "${TMPDIR:-/tmp}/T624.test"; exit 1; }
echo PASS