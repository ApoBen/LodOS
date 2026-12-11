#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
shellcheck -S warning scripts/*.sh || exit 1
bash -n scripts/phone-flatpak-test.sh
echo PASS
