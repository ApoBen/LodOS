#!/bin/bash
set -e; set -o pipefail
export LC_ALL=C
cd /mnt/SSD/LodOS
S=scripts/make-driver-index.py; [ -f "$S" ] || { echo "no script"; exit 1; }
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
bash scripts/package-gpu-driver.sh >/dev/null 2>&1
cp build/dist/panvk-g7xx-*.tar.gz "$W/"
# a junk tarball without manifest must be skipped
mkdir -p "$W/j/junk"; echo x > "$W/j/junk/a"; tar czf "$W/junk.tar.gz" -C "$W/j" junk; rm -rf "$W/j"
python3 -I "$S" "$W" --base-url https://example.org/d 2>"$W/err" || { cat "$W/err"; echo rc; exit 1; }
python3 -I - "$W" <<'PY'
import json,sys,hashlib,os,glob
d=sys.argv[1]; ix=json.load(open(d+"/drivers-index.json"))
assert ix["schema"]==1, "schema"
dr=ix["drivers"]; assert len(dr)==1, "want 1 driver (junk skipped), got %d"%len(dr)
e=dr[0]; f=glob.glob(d+"/panvk-g7xx-*.tar.gz")[0]; b=open(f,"rb").read()
assert e["file"]==os.path.basename(f), "file"
assert e["url"]=="https://example.org/d/"+e["file"], "url "+e["url"]
assert e["sha256"]==hashlib.sha256(b).hexdigest(), "sha"
assert int(e["size"])==len(b), "size"
for k in ("name","lib_sha256","source_repo","source_commit","license","arch"): assert e.get(k), k
assert e["lib_sha256"][:12] in e["file"], "lib sha vs name"
print("index ok", e["file"])
PY
grep -qi junk "$W/err" || { echo "no warning for junk tarball"; exit 1; }
cp "$W/drivers-index.json" "$W/a.json"; python3 -I "$S" "$W" --base-url https://example.org/d 2>/dev/null
cmp -s "$W/a.json" "$W/drivers-index.json" || { echo "not deterministic"; exit 1; }
E=$(mktemp -d); set +e; python3 -I "$S" "$E" >/dev/null 2>&1; rc=$?; set -e; rmdir "$E"
[ $rc = 2 ] || { echo "empty dir rc=$rc want 2"; exit 1; }
grep -q '## driver index (T208)' docs/research/panvk-kbase.md || { echo doc; exit 1; }
echo PASS
