#!/bin/bash
set -e; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
f=docs/research/gnome49-proot.md; [ -s $f ] || { echo "no doc"; exit 1; }
grep -qE '^SEARCHED=.{10,}' $f || { echo SEARCHED; exit 1; }
grep -qE '^GNOME_VERSION=(49|5[0-9])\.' $f || { echo "GNOME_VERSION <49 or missing"; exit 1; }
grep -qE '^STARTED=(yes|no)$' $f || { echo STARTED; exit 1; }
grep -qE '^BLOCKERS=.{3,}' $f || { echo BLOCKERS; exit 1; }
grep -qE '^VERDICT=(go|shim-gaps|no-go) .{15,}' $f || { echo VERDICT; exit 1; }
grep -qE '^NEXT=.{10,}' $f || { echo NEXT; exit 1; }
grep -qE "^SHELL_STDERR=.{20,}" $f || { echo "SHELL_STDERR= (gnome-shell run output) required"; exit 1; }
if grep -q '^STARTED=yes' $f; then [ -s docs/screens/T402-gnome.png ] && file docs/screens/T402-gnome.png | grep -q PNG || { echo "STARTED=yes needs PNG"; exit 1; }; fi
echo PASS
