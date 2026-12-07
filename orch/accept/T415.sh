#!/bin/bash
set -e; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
s=scripts/guest-gamemode-setup.sh
[ -x $s ] || { echo "no script"; exit 1; }
bash -n $s
command -v shellcheck >/dev/null && shellcheck -S error $s
t=$(mktemp -d); trap 'rm -rf $t' EXIT
out=$($s "$t" --dry-run 2>&1) || { echo "dry-run failed"; echo "$out" | tail -5; exit 1; }
[ -z "$(ls -A $t)" ] || { echo "dry-run wrote files"; exit 1; }
for w in lodos-wine-run lodos-gamemode.desktop Hades.exe; do grep -q "$w" <<<"$out" || { echo "dry-run missing $w"; exit 1; }; done
$s "$t" >/dev/null 2>&1 || { echo "real run failed"; exit 1; }
d=$t/usr/share/applications/lodos-gamemode.desktop
grep -q '^Name=Oyun Modu' $d && grep -q '^Exec=' $d || { echo "bad desktop"; exit 1; }
[ -x $t/usr/local/bin/lodos-wine-run ] || { echo "no runner"; exit 1; }
grep -q 'box64' $t/usr/local/bin/lodos-wine-run || { echo "runner lacks box64"; exit 1; }
$s "$t" >/dev/null 2>&1 || { echo "not idempotent"; exit 1; }
grep -q '^DRYRUN_OK=1' docs/research/linux-game-launcher.md || { echo "no T415 section"; exit 1; }
echo PASS
