#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
D=docs/research/wine-android-wx.md
[ -s $D ] || { echo "missing doc"; exit 1; }
for h in '## Reuse scan' '## Android rules' '## Options for LodOS'; do grep -q "^$h" $D || { echo "missing section $h"; exit 1; }; done
n=$(awk '/^## Reuse scan/{f=1;next} /^## /{f=0} f' $D | grep -oE 'https://(github\.com|gitlab\.[a-z.]+|codeberg\.org)/[^ )]+' | sort -u | wc -l)
[ $n -ge 4 ] || { echo "reuse scan needs >=4 repo URLs (got $n)"; exit 1; }
awk '/^## Reuse scan/{f=1;next} /^## /{f=0} f' $D | grep -qiE 'targetSdk' || { echo "reuse scan lacks targetSdk findings"; exit 1; }
awk '/^## Android rules/{f=1;next} /^## /{f=0} f' $D | grep -qiE 'execmod|execmem|W\^X' || { echo "android rules lack execmod/W^X facts"; exit 1; }
grep -qE '^VERDICT: .{10,}' $D || { echo "no VERDICT line"; exit 1; }
grep -qE '/home/[a-z]+' $D && { echo "personal path in doc"; exit 1; }
echo PASS
