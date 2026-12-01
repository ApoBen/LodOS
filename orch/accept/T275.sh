#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
S=scripts/tawcroot-spike.sh; D=docs/upstream/tawc-issue.md
bash -n $S; grep -qE 'TAWC_COMMIT=\$\{TAWC_COMMIT:-a49a4075228f4801dadc1eee584aed33fe8ea4ce\}' $S || { echo "TAWC_COMMIT env override with old default missing"; exit 1; }
grep -q 'TAWC_NO_PATCH' $S || { echo "no TAWC_NO_PATCH switch"; exit 1; }
[ -f $D ] || { echo "no $D"; exit 1; }
if grep -q '^STATUS: fixed upstream [0-9a-f]\{7,\}' $D; then
  grep -qi 'fixed upstream' UPSTREAM.md || { echo "UPSTREAM.md not updated"; exit 1; }
else
  grep -q '^TITLE: .\{10,\}' $D || { echo "no TITLE"; exit 1; }
  for h in '## Human description' '## Repro' '## Expected / Actual' '## Proposed fix'; do grep -q "^$h" $D || { echo "missing $h"; exit 1; }; done
  grep -qF '<!-- USER: write 1-3 sentences in your own words here -->' $D || { echo "human placeholder missing"; exit 1; }
  grep -q '^LLM disclosure:' $D || { echo "no LLM disclosure"; exit 1; }
  grep -qE 'wmww/tawc' $D && grep -qE '[0-9a-f]{40}' $D || { echo "repro must name tawc main sha"; exit 1; }
  ls patches/tawc/*main*.patch >/dev/null 2>&1 || { echo "no rebased main patch"; exit 1; }
  grep -qi 'draft ready' UPSTREAM.md || { echo "UPSTREAM.md not updated"; exit 1; }
fi
grep -qE '/home/[a-z]+|@gmail' $D && { echo "personal data in draft"; exit 1; }
echo PASS
