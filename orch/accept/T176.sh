#!/bin/bash
set -e; set -o pipefail
cd /mnt/SSD/LodOS
O=$(timeout 40m bash scripts/tawcroot-spike.sh 2>&1) || { tail -30 <<<"$O"; echo "script rc!=0"; exit 1; }
grep -E '^(TIME|TAWCROOT_|PROOT_)' <<<"$O" || true
grep -qE '^TIME tawcroot true200=[0-9]+' <<<"$O" || { echo "no tawcroot timing"; exit 1; }
grep -qE '^TIME proot true200=[0-9]+' <<<"$O" || { echo "no proot timing"; exit 1; }
grep -q '^TAWCROOT_OK apt-get' <<<"$O" || { echo "apt-get did not run under tawcroot"; exit 1; }
test -d third_party/src/tawc/tawcroot
D=docs/research/tawcroot.md; test -s $D
grep -qiE 'verdict' $D && grep -qiE 'license' $D
echo PASS
