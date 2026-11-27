set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
O=build/release-accept-lite
rm -rf $O
timeout 30m bash scripts/make-rootfs-release.sh --arch arm64 --url-base https://example.invalid/lodos --out $O >/tmp/T100.full.log 2>&1 || { tail -20 /tmp/T100.full.log; exit 1; }
timeout 30m bash scripts/make-rootfs-release.sh --arch arm64 --variant lite --url-base https://example.invalid/lodos --out $O 2>&1 | tail -20 | tee /tmp/T100.log
full=$O/debian-trixie-arm64.tar.gz; lite=$O/debian-trixie-arm64-lite.tar.gz; m=$O/rootfs-manifest.json
[ -s "$full" ] && [ -s "$lite" ] && [ -s "$m" ]
s1=$(sha256sum "$lite" | cut -d' ' -f1)
python3 -I - "$m" "$s1" "$full" "$lite" <<'PY'
import json,sys,os
j=json.load(open(sys.argv[1]))
assert "arm64" in j and "arm64-lite" in j, list(j)
l=j["arm64-lite"]; assert l["sha256"]==sys.argv[2], (l["sha256"],sys.argv[2])
assert l["url"].endswith("debian-trixie-arm64-lite.tar.gz"), l["url"]
fs,ls=os.path.getsize(sys.argv[3]),os.path.getsize(sys.argv[4])
print("full=%d lite=%d ratio=%.3f"%(fs,ls,ls/fs))
assert ls < fs*0.95, "lite must be >=5% smaller"
PY
L=$(tar -tzf "$lite")
echo "$L" | grep -qE '^\./usr/bin/apt$|^usr/bin/apt$'
echo "$L" | grep -q 'etc/dpkg/dpkg.cfg.d/01-lodos-lite'
! echo "$L" | grep -qE 'usr/share/man/man1/.+\.gz$'
! echo "$L" | grep -qE 'usr/share/doc/[^/]+/changelog'
tar -xzOf "$lite" ./etc/dpkg/dpkg.cfg.d/01-lodos-lite 2>/dev/null | grep -q 'path-exclude' || tar -xzOf "$lite" etc/dpkg/dpkg.cfg.d/01-lodos-lite | grep -q 'path-exclude'
mv "$lite" /tmp/T100.first.tar.gz
timeout 30m bash scripts/make-rootfs-release.sh --arch arm64 --variant lite --url-base https://example.invalid/lodos --out $O >/dev/null 2>&1
s2=$(sha256sum "$lite" | cut -d' ' -f1); echo "lite sha1=$s1 sha2=$s2"; [ "$s1" = "$s2" ]
rm -f /tmp/T100.first.tar.gz
git diff --quiet -- android/app/src/main/assets/rootfs-manifest.json
grep -qi 'lite variant' docs/research/P1-rootfs-release.md
echo PASS
