#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
W=.github/workflows/drivers.yml
[ -f $W ] || { echo "no $W"; exit 1; }
python3 - "$W" <<'PY'
import sys,yaml
d=yaml.safe_load(open(sys.argv[1]))
on=d.get(True) or d.get("on")
assert "workflow_dispatch" in on, "no workflow_dispatch"
assert d.get("permissions",{}).get("contents")=="read", "permissions must be contents: read"
jobs=d["jobs"]; assert {"turnip","panvk"}<=set(jobs), "need turnip+panvk jobs"
for n in ("turnip","panvk"):
    j=jobs[n]; s=yaml.dump(j)
    assert j.get("runs-on")=="ubuntu-24.04-arm", n+" runs-on"
    c=j.get("container"); c=c.get("image") if isinstance(c,dict) else c
    assert c and c.startswith("debian:trixie"), n+" container"
    assert "upload-artifact" in s, n+" no upload-artifact"
assert "build-turnip-glibc.sh" in yaml.dump(jobs["turnip"]) and "build-panvk-jim-glibc.sh" in yaml.dump(jobs["panvk"]), "scripts not called"
print("yaml ok")
PY
grep -qi 'zenithblue\|build-panvk-kbase-glibc' $W && { echo "zenithblue must not be in CI"; exit 1; }
for s in scripts/build-turnip-glibc.sh scripts/build-panvk-jim-glibc.sh; do
  bash -n $s; grep -qE 'uname -m|LODOS_NATIVE' $s || { echo "no native path in $s"; exit 1; }
  grep -q 'cross-file\|CROSS' $s || { echo "cross path removed from $s"; exit 1; }
done
grep -q 'COMMIT=ddaf85e353442d9d7f192fdcf1823e652e3f2ee3' scripts/build-turnip-glibc.sh || { echo "turnip pin changed"; exit 1; }
echo PASS
