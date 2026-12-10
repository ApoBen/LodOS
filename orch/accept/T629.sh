#!/bin/bash
cd "$(git rev-parse --show-toplevel)"
y=.github/workflows/release.yml; s=docs/site/index.html
grep -q 'cp "\$apk" LodOS.apk' "$y" || { echo "no LodOS.apk copy"; exit 1; }
[ "$(grep -c 'gh release .*LodOS\.apk' "$y")" -ge 2 ] || { echo "LodOS.apk not in both upload+create"; exit 1; }
grep -q 'LodOS-\$RELEASE_VER-arm64.apk' "$y" || { echo "versioned apk removed"; exit 1; }
python3 -c "import yaml,sys; yaml.safe_load(open('$y'))" 2>/dev/null || { python3 -c "import yaml" 2>/dev/null && { echo "yaml invalid"; exit 1; }; }
! grep -q 'Henüz değil' "$s" || { echo "TR FAQ still Henüz değil"; exit 1; }
! grep -q 'f4:"Not yet' "$s" || { echo "EN FAQ still Not yet"; exit 1; }
! grep -q 's:"pl",tr:\["İlk herkese açık sürüm' "$s" || { echo "roadmap release still planned"; exit 1; }
echo PASS
