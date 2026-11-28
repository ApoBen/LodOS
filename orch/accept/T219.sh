#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
D=docs/research/panvk-dxvk-gap.md; J=docs/research/panvk-features-g720.json
[ -f $D ] && [ -f $J ] || { echo missing; exit 1; }
for h in Summary Method "Item table" "DXVK verdict" "vkd3d-proton verdict" "Gaps and options" "Recommended next tasks"; do grep -q "^## $h" $D || { echo "no $h"; exit 1; }; done
n=$(grep -oE 'gitlab\.freedesktop\.org/mesa/mesa[^ )]*' $D | sort -u | wc -l); [ $n -ge 10 ] || { echo "links $n"; exit 1; }
O=$(python3 -I tools/vk-gap.py docs/research/mali-g720-vk.json data/vk-requirements/dxvk-2.7.1.json data/vk-requirements/vkd3d-proton-3.1.json 2>&1)
for it in $(echo "$O" | grep -oE '^(MISSING|UNKNOWN) (ext|feat) [A-Za-z0-9_]+' | awk '{print $3}' | sort -u); do grep -q "$it" $D || { echo "item $it not covered"; exit 1; }; done
P=$(python3 -I tools/vk-gap.py $J data/vk-requirements/dxvk-2.7.1.json 2>&1); echo "$P" | grep VERDICT
grep -qE '^VERDICT .*init=(yes|no)' <<<"$P" || { echo "json not accepted by vk-gap"; exit 1; }
v=$(echo "$P" | grep -oE 'VERDICT.*' | head -1); grep -qF "$(echo "$v" | cut -c1-30)" $D || { echo "verdict not pasted"; exit 1; }
echo PASS
