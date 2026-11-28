#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
python3 -I -m unittest -q tools/test_license_audit.py 2>&1 | tail -3 || { echo "unittest fail"; exit 1; }
W=$(mktemp -d); trap 'rm -rf $W' EXIT
mkdir -p $W/third_party/a $W/third_party/b $W/third_party/c $W/third_party/d $W/patches
printf '                    GNU GENERAL PUBLIC LICENSE\n                       Version 3, 29 June 2007\n\nfor software and other kinds of works. proprietary programs ...\n' > $W/third_party/a/COPYING
printf '                  GNU LESSER GENERAL PUBLIC LICENSE\n                       Version 2.1, February 1999\n proprietary\n' > $W/third_party/b/LICENSE
printf 'MIT License\n\nPermission is hereby granted, free of charge\n' > $W/third_party/c/LICENSE
printf 'ACME END USER LICENSE AGREEMENT\nAll rights reserved. This proprietary software may not be redistributed.\n' > $W/third_party/d/LICENSE
echo x > $W/main.c; (cd $W && git init -q && git add -A && git -c user.name=t -c user.email=t@t commit -qm t)
set +e; S=$(python3 -I tools/license-audit.py $W 2>&1); src=$?; set -e
echo "$S" | grep -E 'INCOMPAT|SUMMARY'
[ $src = 2 ] || { echo "synthetic rc=$src want 2"; exit 1; }
echo "$S" | grep INCOMPAT | grep -q 'third_party/d' || { echo "EULA not flagged"; exit 1; }
echo "$S" | grep INCOMPAT | grep -qE 'third_party/(a|b|c)' && { echo "false positive"; exit 1; }
set +e; O=$(python3 -I tools/license-audit.py . 2>&1); rc=$?; set -e; echo "$O" | tail -1
[[ $(echo "$O" | tail -1) =~ incompat=0$ ]] && [ $rc = 0 ] || { echo "$O" | grep INCOMPAT | head; exit 1; }
grep -qi 'local-only' docs/LICENSE-AUDIT.md || { echo "no local-only table"; exit 1; }
echo PASS
