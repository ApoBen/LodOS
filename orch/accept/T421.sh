#!/bin/bash
set -e; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
F=docs/research/gamenative-vulkan.md; [ -s $F ] || { echo "no doc"; exit 1; }
for k in 'WRAPPER_REPO=[^ ]+@[0-9a-f]{7}' 'WSI_PATH=[^ ]+' 'NEEDS_DRI3=(yes|no)' 'SHM_FALLBACK=(yes|no)' 'ENV=.+' 'FILES=.+' 'VERDICT=.+'; do
  grep -qE "$k" $F || { echo "missing $k"; exit 1; }; done
[ "$(grep -cE '[A-Za-z0-9_./-]+\.(c|cpp|h|kt|java):[0-9]+' $F)" -ge 3 ] || { echo "need >=3 file:line cites"; exit 1; }
echo PASS
