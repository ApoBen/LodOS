#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
[ -x scripts/install-systemctl-shim.sh ] && [ -x scripts/selftest-systemctl-shim.sh ] || { echo "scripts missing"; exit 1; }
grep -qi 'systemctl-replacement' THIRD_PARTY.md || { echo "no THIRD_PARTY row"; exit 1; }
out=$(timeout 300 bash scripts/selftest-systemctl-shim.sh 2>&1) || { echo "$out" | tail -30; exit 1; }
grep -q 'SHIM_SELFTEST=ok' <<<"$out" || { echo "$out" | tail -30; exit 1; }
echo PASS
