#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
F=scripts/phone-gpu-client.sh
bash -n "$F"
grep -q 'wait-for-device' "$F" || { echo "no wait"; exit 1; }
grep -qE 'RETRY=' "$F" || { echo "no RETRY line"; exit 1; }
grep -qE 'not found' "$F" || { echo "no drop detect"; exit 1; }
echo PASS
