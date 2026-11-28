#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
set +e; O=$(python3 -I tools/license-audit.py . 2>&1); set -e; L=$(echo "$O" | tail -1); echo "$L"
[[ $L =~ spdx=([0-9]+)\ nospdx=0 ]] && [ ${BASH_REMATCH[1]} -ge 250 ] || { echo "nospdx not 0 or too few spdx"; exit 1; }
for f in $(git ls-files 'scripts/*.sh' 'scripts/**/*.sh'); do head -1 $f | grep -q '^#!' || { echo "shebang moved $f"; exit 1; }; bash -n $f || exit 1; done
for f in $(git ls-files '*.py' | grep -v '^orch/'); do python3 -I -m py_compile $f || exit 1; done
git diff --quiet HEAD -- 'patches/*.patch' 'patches/**/*.patch' 'third_party/*' || { echo "touched patches/third_party"; exit 1; }
n=$(git grep -l 'SPDX-License-Identifier: GPL-3.0-or-later' -- ':!orch' ':!third_party' ':!patches' | wc -l); [ $n -ge 250 ] || { echo "only $n headers"; exit 1; }
echo PASS
