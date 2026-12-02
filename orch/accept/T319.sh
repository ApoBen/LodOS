#!/bin/bash
set -e; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
f=docs/upstream/systemd-user-shim-prs.md
[ -s "$f" ] || { echo FAIL doc; exit 1; }
for p in patches/systemd-user-shim/000[1-7]-*.patch; do b=$(basename "$p" .patch); grep -qF "${b:0:4}" "$f" || { echo "FAIL missing $b"; exit 1; }; done
grep -Eq 'APPLIES=(yes|no)' "$f" || { echo FAIL applies; exit 1; }
! grep -Eq '/mnt/|orch/|ai\.md|@gmail' "$f" || { echo FAIL private/internal path; exit 1; }
echo PASS
