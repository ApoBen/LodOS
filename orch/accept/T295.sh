#!/bin/bash
export LC_ALL=C; set -e
cd "$(git rev-parse --show-toplevel)"
grep -q 'install-systemctl-shim' scripts/guest-setup.sh || { echo "FAIL: guest-setup.sh does not call installer"; exit 1; }
bash -n scripts/guest-setup.sh scripts/install-systemctl-shim.sh scripts/make-rootfs-release.sh
grep -rl 'install-systemctl-shim' docs README.md 2>/dev/null | head -1 | grep -q . || { echo "FAIL: not documented"; exit 1; }
bash orch/accept/T285.sh >/tmp/t295.log 2>&1 || { tail -20 /tmp/t295.log; echo FAIL; exit 1; }
echo PASS
