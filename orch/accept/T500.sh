#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
O=$(timeout 30m bash scripts/phone-share-test.sh 2>&1) || { tail -30 <<<"$O"; exit 1; }
for k in ANDROID_DIRS_VISIBLE CLIP_ANDROID_TO_LINUX CLIP_LINUX_TO_ANDROID; do grep -q "^$k=1$" <<<"$O" || { echo "$k missing"; exit 1; }; done
echo PASS
