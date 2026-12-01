#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# T274 selftest for tools/flatpak-bwrap-shim/bwrap: feeds a bwrap-style argv (via --args FD,
# --setenv, --chdir, --dir, --symlink, --ro-bind-data FD) and asserts the guest sees it.
# Runs in the T278 sandbox WITHOUT an outer proot (nested proot hangs on fork, see docs).
# usage: tools/flatpak-bwrap-shim/selftest.sh <rootfs-with-shim-at-/usr/local/bin/bwrap-shim>
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
RFS=${1:?usage: $0 <rootfs>}
read -r -d '' GUEST <<'G' || true
set -e
d=/root/t274-selftest; rm -rf $d; mkdir -p $d
printf 'payload-ok\n' > $d/payload
# argv items NUL-separated, as flatpak writes them for --args
printf '%s\0' --dir $d/dir --symlink usr/bin $d/link --setenv T274_VAR shim-ok \
  --chdir $d --ro-bind-data 9 $d/out.txt -- /bin/sh -c \
  'echo "$T274_VAR"; test -d '$d'/dir && echo dir-ok; test -L '$d'/link && echo link-ok; cat '$d'/out.txt; pwd' > $d/args
exec 9<$d/payload 3<$d/args
env -i PATH=/usr/local/bin:/usr/bin:/bin /usr/local/bin/bwrap-shim --args 3 </dev/null
G
got=$("$ROOT/scripts/spike-sandbox.sh" "$RFS" /bin/sh -c "$GUEST" 2>&1)
want=$'shim-ok\ndir-ok\nlink-ok\npayload-ok\n/root/t274-selftest'
if [ "$got" = "$want" ]; then echo "SHIM_SELFTEST=ok"; else echo "SHIM_SELFTEST=FAIL"; echo "$got"; exit 1; fi
