#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
D=docs/research/systemd-proot.md; L=docs/research/systemd-proot.log
[ -f $D ] && [ -s $L ] || { echo "missing doc or log"; exit 1; }
for h in '## Reuse scan' '## Attempts' '## GNOME 49+ requirements' '## Options'; do grep -q "^$h" $D || { echo "missing section $h"; exit 1; }; done
n=$(awk '/^## Reuse scan/{f=1;next} /^## /{f=0} f' $D | grep -oE 'https://(github\.com|gitlab\.[a-z.]+|codeberg\.org|git\.[a-z.]+|launchpad\.net)/[^ )]+' | sort -u | wc -l)
[ $n -ge 4 ] || { echo "reuse scan needs >=4 repo URLs (got $n)"; exit 1; }
grep -qE '^VERDICT: (real-user-systemd|shim|emulate|none)' $D || { echo "no VERDICT line"; exit 1; }
grep -qE 'systemd --user|systemd.*--user' $L || { echo "log shows no systemd --user attempt"; exit 1; }
grep -q 'systemctl' $L || { echo "log shows no systemctl attempt"; exit 1; }
awk '/^## GNOME 49\+ requirements/{f=1;next} /^## /{f=0} f' $D | grep -qE 'org\.freedesktop\.systemd1|StartUnit|\.target' || { echo "requirements lack concrete systemd calls/units"; exit 1; }
[ $(wc -l < $L) -le 300 ] || { echo "log too long"; exit 1; }
grep -qE '/home/[a-z]+' $D $L && { echo "personal path in doc/log"; exit 1; }
echo PASS
