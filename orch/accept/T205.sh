#!/bin/bash
set -e; set -o pipefail
export LC_ALL=C
cd /mnt/SSD/LodOS
S=scripts/package-gpu-driver.sh; [ -x "$S" ] || { echo "no script"; exit 1; }
rm -rf build/dist/panvk-g7xx-*.tar.gz
O=$(bash "$S" 2>&1) || { echo "$O" | tail; echo "rc"; exit 1; }
T=$(ls build/dist/panvk-g7xx-*.tar.gz | head -1); [ -n "$T" ] || { echo "no tarball"; exit 1; }
H=$(sha256sum build/panvk-jim-glibc/libvulkan_panfrost.so | cut -c1-12)
[[ "$T" == *"$H"* ]] || { echo "name lacks lib sha $H: $T"; exit 1; }
L=$(tar tzf "$T"); echo "$L"
for f in panvk/libvulkan_panfrost.so panvk/panfrost_icd.aarch64.json panvk/manifest.json; do grep -qx "$f" <<<"$L" || { echo "missing $f"; exit 1; }; done
grep -q '^panvk/LICENSES/.' <<<"$L" || { echo "no LICENSES"; exit 1; }
W=$(mktemp -d); tar xzf "$T" -C "$W"
python3 -I - "$W/panvk" <<'PY'
import json,sys,hashlib,os
d=sys.argv[1]; m=json.load(open(d+"/manifest.json"))
lib=open(d+"/libvulkan_panfrost.so","rb").read()
assert m["lib_sha256"]==hashlib.sha256(lib).hexdigest(),"sha"
assert int(m["lib_size"])==len(lib),"size"
for k in ("source_repo","source_commit","license","arch"): assert m.get(k),k
icd=json.load(open(d+"/panfrost_icd.aarch64.json"))
p=icd["ICD"]["library_path"]; assert not p.startswith("/"),"abs icd path "+p
print("manifest ok",m["source_commit"],p)
PY
rm -rf "$W"
# determinism
cp "$T" /tmp/t205a.tgz; bash "$S" >/dev/null 2>&1; cmp -s /tmp/t205a.tgz "$T" || { echo "not deterministic"; exit 1; }
grep -q '## packaging (T205)' docs/research/panvk-kbase.md || { echo doc; exit 1; }
echo PASS
