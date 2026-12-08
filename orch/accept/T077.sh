#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
O=build/release-accept
rm -rf $O
timeout 30m bash scripts/make-rootfs-release.sh --arch arm64 --url-base https://example.invalid/lodos --out $O 2>&1 | tail -20 | tee /tmp/T077.log
f=$O/debian-trixie-arm64.tar.gz; m=$O/rootfs-manifest.json
[ -s "$f" ] && [ -s "$m" ]
s1=$(sha256sum "$f" | cut -d' ' -f1)
python3 -I - "$m" "$s1" <<'PY'
import json,sys
j=json.load(open(sys.argv[1])); a=j["arm64"]
assert a["sha256"]==sys.argv[2], (a["sha256"],sys.argv[2])
assert a["url"].endswith("debian-trixie-arm64.tar.gz") and a["version"]=="debian-trixie-arm64"
print("manifest ok")
PY
grep -q 'extract ok' /tmp/T077.log
mv "$f" /tmp/T077.first.tar.gz
timeout 30m bash scripts/make-rootfs-release.sh --arch arm64 --url-base https://example.invalid/lodos --out $O >/dev/null 2>&1
s2=$(sha256sum "$f" | cut -d' ' -f1); echo "sha1=$s1 sha2=$s2"; [ "$s1" = "$s2" ]
git diff --quiet -- android/app/src/main/assets/rootfs-manifest.json
grep -qi 'reproduc' docs/research/P1-rootfs-release.md
rm -f /tmp/T077.first.tar.gz
echo PASS
