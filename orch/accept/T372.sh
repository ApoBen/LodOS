#!/bin/bash
set -e; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
R=README.md
grep -q 'PanVK' $R || { echo "no PanVK"; exit 1; }
! grep -qE 'Ne yapar|Gereksinimler|Derleme|Yol haritası|Lisans$' $R || { echo "Turkish headings remain"; exit 1; }
grep -qiE 'mali' $R && grep -qiE 'rootless|no root' $R || { echo "missing key facts"; exit 1; }
grep -q 'patches/tawc' $R || { echo "no upstream section"; exit 1; }
grep -q 'PanVK' README.tr.md || { echo "tr not synced"; exit 1; }
echo PASS
