#!/bin/bash
set -e; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
F=docs/research/gamenative-vulkan.md; grep -q '## X server DRI3 (T422)' $F || { echo "no section"; exit 1; }
S=$(sed -n '/## X server DRI3 (T422)/,$p' $F)
for k in 'GN_XSERVER=[^ ]+' 'GN_DRI3=[^ ]+:[0-9]+' 'GN_PRESENT=[^ ]+' 'XWAYLAND_PC_EXT=.+' 'TERMUX_X11_DRI3=(yes|no)' 'OPTIONS=.+' 'PICK=[ABC]' 'LICENSE=.+'; do
  echo "$S" | grep -qE "$k" || { echo "missing $k"; exit 1; }; done
[ "$(echo "$S" | grep -cE '[A-Za-z0-9_./-]+\.(c|cpp|h|kt|java):[0-9]+')" -ge 3 ] || { echo "need >=3 cites"; exit 1; }
echo PASS
