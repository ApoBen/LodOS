#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
S=$(ls -d native/lodos-w?/src)
grep -q 'Java_org_lodos_app_DisplayActivity_presentedFrames' $S/lib.rs || { echo "no JNI export"; exit 1; }
n=$(grep -rn 'note_frame_posted()' $S | grep -v 'fn note_frame_posted' | grep -vc 'mod tests\|#\[test\]' || true)
[ "$n" -ge 3 ] || { echo "note_frame_posted called at $n sites (need SHM+AHB paths + test)"; exit 1; }
[ "$(grep -rc 'static FRAMES_POSTED' $S | awk -F: '{s+=$2} END{print s}')" = 1 ] || { echo "FRAMES_POSTED must be defined once"; exit 1; }
O=$(cd "$S/.." && timeout 30m cargo test --features headless 2>&1) || { tail -30 <<<"$O"; echo "cargo test failed"; exit 1; }
grep -q 'test result: ok' <<<"$O" || { echo "no test result"; exit 1; }
echo PASS
