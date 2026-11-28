#!/bin/bash
set -e; set -o pipefail
export LC_ALL=C
cd /mnt/SSD/LodOS
for f in tools/vk-gap.py data/vk-requirements/dxvk-2.7.1.json data/vk-requirements/vkd3d-proton-3.1.json docs/research/dxvk-vkd3d-gap.md; do [ -f "$f" ] || { echo "missing $f"; exit 1; }; done
python3 -I - <<'PY'
import json
for f in ("data/vk-requirements/dxvk-2.7.1.json","data/vk-requirements/vkd3d-proton-3.1.json"):
    j=json.load(open(f)); e=j["extensions_required"]; ft=j["features_required"]
    assert len(e)>=5 and all(x.startswith("VK_") for x in e),f+" exts"
    assert len(ft)>=3,f+" feats"; assert "@" in j["source"],f+" source"
d=json.load(open("data/vk-requirements/dxvk-2.7.1.json"))
assert "VK_KHR_swapchain" in d["extensions_required"] or "VK_EXT_robustness2" in d["extensions_required"] or "VK_EXT_transform_feedback" in d["extensions_required"]+d.get("extensions_optional",[]),"dxvk list implausible"
print("req ok")
PY
O=$(python3 -I tools/vk-gap.py docs/research/mali-g720-vk.json data/vk-requirements/dxvk-2.7.1.json data/vk-requirements/vkd3d-proton-3.1.json 2>&1); echo "$O" | tail -25
grep -qE '^VERDICT .*dxvk.* init=(yes|no) missing=[0-9]+' <<<"$O" || { echo "no dxvk verdict"; exit 1; }
grep -qE '^VERDICT .*vkd3d.* init=(yes|no) missing=[0-9]+' <<<"$O" || { echo "no vkd3d verdict"; exit 1; }
# T004 found Mali blob lacks robustness2 -> must be flagged if dxvk requires it
if python3 -I -c 'import json,sys;sys.exit(0 if "VK_EXT_robustness2" in json.load(open("data/vk-requirements/dxvk-2.7.1.json"))["extensions_required"] else 1)'; then
  grep -q 'MISSING ext VK_EXT_robustness2' <<<"$O" || { echo "robustness2 not flagged"; exit 1; }
fi
# synthetic: all-present json must yield missing=0
T=$(mktemp); python3 -I - "$T" <<'PY'
import json,sys
r=json.load(open("data/vk-requirements/dxvk-2.7.1.json"))
json.dump({"synthetic_all":True,"extensions":r["extensions_required"],"features":r["features_required"]},open(sys.argv[1],"w"))
PY
grep -q 'synthetic' tools/vk-gap.py || { echo "tool must support synthetic {extensions,features} json for testing"; exit 1; }
O2=$(python3 -I tools/vk-gap.py "$T" data/vk-requirements/dxvk-2.7.1.json 2>&1); rm -f "$T"
grep -qE '^VERDICT .* init=yes missing=0' <<<"$O2" || { echo "$O2" | tail; echo "synthetic not clean"; exit 1; }
grep -qi 'robustness2\|missing' docs/research/dxvk-vkd3d-gap.md || { echo doc; exit 1; }
echo PASS
