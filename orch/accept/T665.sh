#!/bin/bash
cd "$(git rev-parse --show-toplevel)" || exit 1
grep -q '^RESULT: FACTS=8' orch/tasks/T665.md || { echo "no RESULT"; exit 1; }
f=docs/funding/facts.md; [ -s $f ] || exit 1
[ "$(grep -c '^## ' $f)" -ge 8 ] || { echo "need 8 sections"; exit 1; }
grep -qiE 'P7RSON|@gmail|abdullah' $f && { echo "personal data"; exit 1; }
echo PASS
