#!/bin/bash
set -e; export LC_ALL=C.UTF-8; cd "$(git rev-parse --show-toplevel)"
T=README.tr.md; [ -f $T ] || exit 1
a=$(wc -l < README.md); b=$(wc -l < $T); [ $b -ge $((a*8/10)) ] || { echo "short $b vs $a"; exit 1; }
grep -q 'README.tr.md' README.md && grep -q 'README.md' $T || { echo switch; exit 1; }
c=$(grep -o '[ğüşıöçİĞŞÜÖÇ]' $T | wc -l); [ $c -ge 100 ] || { echo "not turkish $c"; exit 1; }
[ $(grep -c '```' README.md) = $(grep -c '```' $T) ] || { echo "code blocks differ"; exit 1; }
for u in $(grep -oE 'https?://[^ )>"]+' README.md | sort -u); do grep -qF "$u" $T || { echo "lost link $u"; exit 1; }; done
echo PASS
