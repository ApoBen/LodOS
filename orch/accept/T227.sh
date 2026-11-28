#!/bin/bash
set -e; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
D=docs/research/panvk-missing-features-plan.md; [ -f $D ] || exit 1
[ $(wc -l < $D) -ge 200 ] || { echo short; exit 1; }
for h in Summary "Per-feature analysis" "Order of work" "Upstream strategy" "Test plan" References; do grep -q "^## $h" $D || { echo "no $h"; exit 1; }; done
for k in fillModeNonSolid multiViewport shaderClipDistance shaderCullDistance geometryShader transform_feedback robustImageAccess2; do grep -q "^### .*$k" $D || { echo "no ### $k"; exit 1; }; done
[ $(grep -oE 'gitlab\.freedesktop\.org/mesa/mesa[^ )]*' $D | sort -u | wc -l) -ge 15 ] || { echo links; exit 1; }
[ $(grep -oE 'dEQP-VK\.[A-Za-z0-9_.*]+' $D | sort -u | wc -l) -ge 7 ] || { echo deqp; exit 1; }
echo PASS
