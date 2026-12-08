#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
out=$(shellcheck -S warning -i SC2164 scripts/*.sh 2>&1 || true); [ -z "$out" ] || { echo "$out" | head; exit 1; }
bash scripts/selftest.sh >/dev/null 2>&1 || { echo selftest failed; exit 1; }
echo PASS
