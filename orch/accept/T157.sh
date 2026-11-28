#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
for a in x86_64 aarch64; do
  timeout 20m bash scripts/build-lodos-ime.sh $a >/tmp/T157.$a.log 2>&1 || { tail -30 /tmp/T157.$a.log; echo "build $a failed"; exit 1; }
  B=build/lodos-ime/$a/lodos-ime
  f=$(file -L $B); echo "$f"
  grep -q 'statically linked' <<<"$f" || { echo "$a not static"; exit 1; }
done
grep -q 'ARM aarch64' <<<"$(file -L build/lodos-ime/aarch64/lodos-ime)"
grep -q 'x86-64' <<<"$(file -L build/lodos-ime/x86_64/lodos-ime)"
v=$(env -i build/lodos-ime/x86_64/lodos-ime --version); echo "$v"; grep -q '^lodos-ime ' <<<"$v"
! strings build/lodos-ime/x86_64/lodos-ime | grep -qi 'libWayland-client.so' || { echo "dlopens system WL client lib"; exit 1; }
grep -q 'build-lodos-ime.sh' docs/design/ime-bridge.md
(cd native/lodos-ime && cargo test --locked -q >/tmp/T157.test.log 2>&1) || { tail -20 /tmp/T157.test.log; echo "tests fail"; exit 1; }
echo PASS
