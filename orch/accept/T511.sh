#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
python3 -I - <<'PY'
import re, os, sys, glob
files = ['README.md'] + glob.glob('docs/**/*.md', recursive=True) + glob.glob('patches/**/README.md', recursive=True)
bad = []
for f in files:
    txt = open(f, encoding='utf-8', errors='replace').read()
    for m in re.finditer(r'\]\(([^)\s#]+)(#[^)]*)?\)', txt):
        t = m.group(1)
        if re.match(r'^(https?:|mailto:)', t):
            continue
        if not os.path.exists(os.path.normpath(os.path.join(os.path.dirname(f), t))):
            bad.append(f'{f}: {t}')
print('\n'.join(bad[:60]))
sys.exit(1 if bad else 0)
PY
