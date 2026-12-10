#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
F="scripts/pc-desktop.sh scripts/pc-gamemode.sh scripts/pc-phoc-ahb.sh scripts/pc-gnome-shell-nested-proof.sh scripts/fetch-box64-glibc.sh scripts/build-panvk-kbase-glibc.sh"
shellcheck -S warning $F >/tmp/t577.sc 2>&1 || { head -20 /tmp/t577.sc; echo "shellcheck findings"; exit 1; }
for f in $F; do bash -n "$f" || { echo "syntax $f"; exit 1; }; done
echo PASS
