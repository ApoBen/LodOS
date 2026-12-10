#!/bin/bash
cd "$(git rev-parse --show-toplevel)"
grep -q "example.invalid" android/app/src/main/assets/rootfs-manifest.json && { echo "placeholder URL"; exit 1; }
grep -q '"0000000000000000' android/app/src/main/assets/rootfs-manifest.json && { echo "zero sha"; exit 1; }
grep -qE "^RESULT: ARCHIVE=.* EMU_EXTRACT_OK=1" orch/tasks/T622.md || { echo "no RESULT"; exit 1; }
f=$(grep -oP '^RESULT: ARCHIVE=\K\S+' orch/tasks/T622.md); [ -s "build/release/$f" ] || { echo "archive missing"; exit 1; }
[ "$(stat -c %s build/release/$f)" -lt 2147483648 ] || { echo "asset >= 2GiB"; exit 1; }
sha=$(sha256sum "build/release/$f" | cut -d' ' -f1); grep -q "$sha" android/app/src/main/assets/rootfs-manifest.json || { echo "sha mismatch"; exit 1; }
echo PASS
