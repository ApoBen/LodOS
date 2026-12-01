#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
D=docs/research/flatpak-proot.md; L=docs/research/flatpak-proot.log
[ -f $D ] && [ -s $L ] || { echo "missing doc or log"; exit 1; }
for h in '## Reuse scan' '## Attempts' '## GPU note' '## Security note'; do grep -q "^$h" $D || { echo "missing section $h"; exit 1; }; done
n=$(awk '/^## Reuse scan/{f=1;next} /^## /{f=0} f' $D | grep -oE 'https://(github\.com|gitlab\.[a-z.]+|codeberg\.org)/[^ )]+' | sort -u | wc -l)
[ $n -ge 3 ] || { echo "reuse scan needs >=3 repo URLs (got $n)"; exit 1; }
grep -qE '^VERDICT: (works|partial|fails)' $D || { echo "no VERDICT line"; exit 1; }
grep -q 'flatpak' $L && grep -qE 'remote-add|install' $L || { echo "log shows no real flatpak attempt"; exit 1; }
[ $(wc -l < $L) -le 300 ] || { echo "log too long"; exit 1; }
grep -qE '/home/[a-z]+' $D $L && { echo "personal path in doc/log"; exit 1; }
if grep -qE '^VERDICT: works' $D; then grep -qE 'flatpak (--user )?run' $L || { echo "works verdict needs a flatpak run in log"; exit 1; }; fi
echo PASS
