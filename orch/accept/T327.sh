#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
O=$(timeout 30m bash scripts/phone-proot-ioctl-bench.sh 2>&1) || { tail -30 <<<"$O"; echo "rc!=0"; exit 1; }
tail -8 <<<"$O"
for r in native proot-old proot-new; do grep -qP "^RUNNER=$r IOCTL_US=[0-9.]+ TCGETS=ok" <<<"$O" || { echo "missing $r row"; exit 1; }; done
old=$(grep -oP '^RUNNER=proot-old IOCTL_US=\K[0-9.]+' <<<"$O"); new=$(grep -oP '^RUNNER=proot-new IOCTL_US=\K[0-9.]+' <<<"$O")
python3 -c "import sys; o,n=$old,$new; sys.exit(0 if n*3<o else 1)" || { echo "no >=3x ioctl gain ($old -> $new)"; exit 1; }
grep -qP '^GPU_FPS(_NEW=[0-9.]+|=skip)' <<<"$O" || { echo "no GPU line"; exit 1; }
grep -q '^## Phone ioctl filter' docs/research/proot-overhead.md || { echo "doc missing"; exit 1; }
echo PASS
