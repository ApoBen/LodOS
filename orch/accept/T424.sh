#!/bin/bash
set -eo pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
F=docs/research/gamenative-vulkan.md; grep -q '## Wrapper sw WSI (T424)' $F || { echo "no section"; exit 1; }
S=$(sed -n '/## Wrapper sw WSI (T424)/,$p' $F)
for k in '^WRAPPER_SW_HONORED=(yes|no)' '^SW_MEM=.+' '^MALI_LINEAR_HOSTVIS=(yes|no|unknown)' '^GN_AHB_DRI3=[^ ]+:[0-9]+'; do
  grep -qE "$k" <<<"$S" || { echo "missing $k"; exit 1; }; done
[ "$(grep -cE '[A-Za-z0-9_./-]+\.(c|cpp|h|java|kt):[0-9]+' <<<"$S")" -ge 3 ] || { echo "need >=3 cites"; exit 1; }
grep -q GameNative-mesa <<<"$(git ls-files third_party/src)" && { echo "third_party committed"; exit 1; }
echo PASS
