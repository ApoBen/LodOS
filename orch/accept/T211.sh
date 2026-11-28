#!/bin/bash
set -e; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
F=docs/ARCHITECTURE.md; [ -f $F ] || { echo "missing $F"; exit 1; }
n=$(wc -l < $F); [ $n -ge 350 ] || { echo "too short $n"; exit 1; }
for h in "Overview" "Repository layout" "Android app" "Guest" "Display path" "Input path" "Audio path" "GPU paths" "Build system" "Patches and upstream" "Testing" "Known limits" "Glossary"; do grep -q "^## $h" $F || { echo "no section $h"; exit 1; }; done
bad=0; for p in $(grep -oE '`[A-Za-z0-9_.-]+/[A-Za-z0-9_./*-]+`' $F | tr -d '`' | sort -u); do case $p in *'*'*) continue;; esac; [ -e "$p" ] || { echo "missing path $p"; bad=1; }; done; [ $bad = 0 ] || exit 1
c=$(grep -oE '`[A-Za-z0-9_.-]+/[A-Za-z0-9_./-]+`' $F | sort -u | wc -l); [ $c -ge 40 ] || { echo "only $c path refs"; exit 1; }
grep -q 'ARCHITECTURE.md' README.md || { echo "README link"; exit 1; }
grep -qi panvk $F && grep -qi turnip $F && grep -qi zink $F || { echo "gpu paths thin"; exit 1; }
echo PASS
