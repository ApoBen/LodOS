#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
W=android/winlator/src/main/java/com/winlator
for p in core container xenvironment xserver winhandler; do [ -d $W/$p ] || { echo "missing package $p"; exit 1; }; done
# vendored unchanged: most files must be byte-identical to upstream
S=build/research/gamenative-src/app/src/main/java/com/winlator
tot=0; same=0; while IFS= read -r f; do tot=$((tot+1)); cmp -s "$f" "$S/${f#$W/}" && same=$((same+1)); done < <(find $W -name '*.java' -o -name '*.kt')
echo "files=$tot identical=$same"; [ $tot -ge 100 ] && [ $((same*100/tot)) -ge 90 ] || { echo "not a 1:1 vendor (need >=100 files, >=90% identical)"; exit 1; }
grep -q 'GameNative' THIRD_PARTY.md || { echo "no THIRD_PARTY entry"; exit 1; }
[ -f patches/gamenative/README.md ] || { echo "no patches/gamenative/README.md"; exit 1; }
grep -qE 'project\(":winlator"\)|projects?\.?":winlator"|":winlator"' android/app/build.gradle* || { echo "app does not depend on :winlator"; exit 1; }
grep -q productFlavors android/app/build.gradle* && { echo "productFlavors (D50)"; exit 1; }
O=$(cd android && timeout 60m ./gradlew -q :winlator:testDebugUnitTest :app:assembleDebug 2>&1) || { echo "KT_ERRORS=$(grep -c '^e: ' <<<"$O" || true)"; grep '^e: ' <<<"$O" | sed -E 's#.*/src/main/java/##; s#:[0-9]+:[0-9]+ .*##' | sort | uniq -c | sort -rn | head -15; grep -m20 '^e: ' <<<"$O"; tail -15 <<<"$O"; echo "gradle failed"; exit 1; }
unzip -l android/app/build/outputs/apk/debug/app-debug.apk | grep -q 'lib/arm64-v8a/libwinlator.so' || { echo "libwinlator.so not in apk"; exit 1; }
bad=$(unzip -l android/app/build/outputs/apk/debug/app-debug.apk | grep -iE 'libredirect|redirect\.tzst|steambootstrap|kgslshim|(steam|ea|rgsc|ubi)host-|xr_unixbridge' || true)
[ -z "$bad" ] || { echo "PROPRIETARY GameNative parts in APK: $bad"; exit 1; }
git ls-files | grep -iE 'libredirect|redirect\.tzst|steambootstrap|kgslshim|(steam|ea|rgsc|ubi)host-.*\.tzst|xr_unixbridge|gamenative.*keystore' && { echo "proprietary file committed"; exit 1; }
echo PASS
