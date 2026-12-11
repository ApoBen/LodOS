#!/bin/bash
cd "$(git rev-parse --show-toplevel)" || exit 1
grep -q "^RESULT: SOUNDTRACK=1" orch/tasks/T677.md || { echo "no RESULT"; exit 1; }
[ -x scripts/make-soundtrack.py ] || [ -f scripts/make-soundtrack.py ] || exit 1
python3 -I scripts/make-soundtrack.py --help >/dev/null 2>&1 || true
[ -s docs/promo/audio/whoosh.wav ] || exit 1
echo PASS
