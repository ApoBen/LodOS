#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
bash -n scripts/rootfs-slim.sh scripts/phone-rootfs-slim.sh
grep -q -- '--in-place' scripts/rootfs-slim.sh || { echo "no --in-place"; exit 1; }
O=$(grep -E '^PHONE_(ROOTFS_BEFORE_MB|ROOTFS_AFTER_MB|SMOKE_OK)=' orch/logs/T452-phone-slim.out 2>/dev/null) || O=""
[ -n "$O" ] || { echo "run scripts/phone-rootfs-slim.sh | tee orch/logs/T452-phone-slim.out"; exit 1; }
echo "$O"
b=$(grep -oP '^PHONE_ROOTFS_BEFORE_MB=\K[0-9]+' <<<"$O"|tail -1); a=$(grep -oP '^PHONE_ROOTFS_AFTER_MB=\K[0-9]+' <<<"$O"|tail -1)
grep -qx 'PHONE_SMOKE_OK=1' <<<"$O" || { echo "smoke failed"; exit 1; }
[ -n "$a" ] && [ -n "$b" ] && [ "$b" -gt 1000 ] && [ $((a*100/b)) -le 70 ] || { echo "need >=30% cut ($b -> $a)"; exit 1; }
grep -qi phone docs/research/rootfs-size.md || { echo "doc row missing"; exit 1; }
echo PASS
