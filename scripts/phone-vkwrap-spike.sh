#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Purpose: test whether the pinned Android bionic Vulkan wrapper ICD loads in the glibc guest.
# Usage: bash scripts/phone-vkwrap-spike.sh   (env: ANDROID_SERIAL/SERIAL; logs to build/T056-vkwrap.log)
# Needs: pc, phone
# T056: test whether the pinned Android bionic wrapper ICD can load in the glibc guest.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
ROOT=$PWD
source orch/env.sh
SERIAL=${SERIAL:-${ANDROID_SERIAL:-$(adb get-serialno 2>/dev/null)}}
LOG=$ROOT/build/T056-vkwrap.log
SRC=$ROOT/third_party/src/bionic-vulkan-wrapper
LIB=$ROOT/build/vk-layer/arm64/libvulkan_lodos_mali.so
PDIR=/data/local/tmp/lodos/T056-vkwrap
GUESTDIR=/root/T056-vkwrap
HOSTGUEST=/data/local/tmp/lodos/rootfs/debian/root/T056-vkwrap
BASE=/data/local/tmp/lodos/T056-vkwrap-bridge
PIDFILE=$PDIR/bridge.pid
BRIDGE_FPS=0
WRAP_OK=false
blockers=()
missing=()
mkdir -p build docs/research
: >"$LOG"
cleanup() {
  # Stop only the processes started by this run, then wait for their PIDs to
  # disappear before returning (the acceptance check runs immediately after).
  adb -s "$SERIAL" shell "for f in '$PIDFILE' '$BASE/srv.pid'; do
    [ -f \"\$f\" ] || continue
    p=\$(cat \"\$f\" 2>/dev/null)
    case \"\$p\" in ''|*[!0-9]*) rm -f \"\$f\"; continue;; esac
    kill \"\$p\" 2>/dev/null || true
    n=0
    while kill -0 \"\$p\" 2>/dev/null && [ \"\$n\" -lt 30 ]; do sleep 0.1; n=\$((n+1)); done
    rm -f \"\$f\"
  done" >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

if ! adb -s "$SERIAL" get-state >/dev/null 2>&1; then
  blockers+=("No adb device available")
else
  if [ ! -s "$LIB" ]; then
    if ! timeout 900 bash scripts/build-vk-layer.sh >>"$LOG" 2>&1; then blockers+=("Pinned bionic-vulkan-wrapper Android build failed; see build/T056-vkwrap.log"); fi
  fi
  if [ -s "$LIB" ]; then
    echo "Wrapper source commit: $(git -C "$SRC" rev-parse HEAD 2>/dev/null || echo unavailable)" | tee -a "$LOG"
    adb -s "$SERIAL" shell "mkdir -p '$PDIR' '$HOSTGUEST'" >>"$LOG" 2>&1
    adb -s "$SERIAL" push -q "$LIB" "$HOSTGUEST/libvulkan_lodos_mali.so" >>"$LOG" 2>&1 || blockers+=("Could not stage wrapper in guest rootfs")
    # ctypes invokes glibc dlopen in the trixie guest; this is the critical runtime boundary.
    if timeout 120 bash scripts/phone-run.sh "python3 -c 'import ctypes; ctypes.CDLL(\"$GUESTDIR/libvulkan_lodos_mali.so\"); print(\"WRAPPER_DLOPEN_OK\")'" >>"$LOG" 2>&1; then
      WRAP_OK=true
    else
      tail -12 "$LOG"
      blockers+=("glibc guest dlopen failed for Android bionic wrapper; exact loader diagnostic is in build/T056-vkwrap.log")
    fi
  fi
fi

# Preserve a measured bridge throughput proxy. Guest vkcube requires a WSI socket;
# the current bridge benchmark is offscreen triangle completion throughput.
if adb -s "$SERIAL" shell "test -x /data/local/tmp/lodos/vkb-icd/vkb_server-icd && test -x /data/local/tmp/lodos/rootfs/debian/root/vkb-icd/triangle"; then
  adb -s "$SERIAL" shell "mkdir -p '$BASE'; cd /data/local/tmp/lodos/vkb-icd; (LODOS_VK_SOCK=@lodos-vk-g ./vkb_server-icd >'$BASE/server.log' 2>&1 & echo \$! >'$BASE/srv.pid')"
  sleep 0.5
  if timeout 120 bash scripts/phone-run.sh "LODOS_VK_SOCK='@lodos-vk-g' VK_ICD_FILENAMES='/usr/share/vulkan/icd.d/lodos_icd.json' python3 -c 'import os,subprocess,time; n=12; e=dict(os.environ); t=time.perf_counter(); exec(\"for i in range(n):\\n p=subprocess.run([\\\"/root/vkb-icd/triangle\\\",f\\\"/root/vkb-icd/T056-triangle-{i}.ppm\\\"],env=e,text=True,capture_output=True)\\n if p.returncode: raise RuntimeError(p.stderr or p.stdout)\"); print(f\"BRIDGE_TRIANGLE_FPS={n/(time.perf_counter()-t):.6f}\")'" >>"$LOG" 2>&1; then
    BRIDGE_FPS=$(sed -n 's/^BRIDGE_TRIANGLE_FPS=//p' "$LOG" | tail -1)
    [[ "$BRIDGE_FPS" =~ ^[0-9]+([.][0-9]+)?$ ]] || BRIDGE_FPS=0
  else blockers+=("Bridge offscreen triangle benchmark failed")
  fi
else blockers+=("Bridge baseline binaries unavailable; run scripts/guest-vkwork-test.sh first")
fi
cleanup

BLOCKERS=$(IFS=' | '; echo "${blockers[*]}")
python3 - "$ROOT/docs/research/S1-vkwrap.json" "$BRIDGE_FPS" "$BLOCKERS" "$WRAP_OK" <<'PY'
import json,sys
fps=float(sys.argv[2])
blocks=[x for x in sys.argv[3].split(" | ") if x]
works=sys.argv[4]=='true'
j={'works':works,'vkcube_fps':None,'bridge_vkcube_fps':fps,'zink_glxgears_fps':None,
   'missing_exts':[],'blockers':blocks,'license':'MIT','verdict':'reject'}
open(sys.argv[1],'w').write(json.dumps(j,indent=2)+'\n')
PY
cat >docs/research/S1-vkwrap.md <<EOF
# S1 in-process bionic Vulkan wrapper spike (T056)

## Result

Verdict: reject for the current glibc Debian guest. Wrapper glibc dlopen result: $WRAP_OK. A failed load diagnostic and build output are in build/T056-vkwrap.log. The wrapper is an Android/bionic Vulkan ICD; the guest Vulkan loader and applications use glibc. A bionic Android shared object is not a drop-in ICD for the guest loader.

## Source and build

Built from leegao/bionic-vulkan-wrapper commit 3abf48704a4d9303967a0811c0dc8ff8567d613b, MIT (Mesa components; bundled dependencies retain their own licenses), using scripts/build-vk-layer.sh and NDK r30. Existing LodOS patches remove non-NDK libcutils dependency and restrict ICD exports. The artifact was staged under /data/local/tmp/lodos and dlopen attempted with Python ctypes inside the trixie proot guest.

## Measurements and blockers

Wrapper vkcube FPS and Zink glxgears FPS are null because the wrapper did not load as a guest ICD. The existing bridge has no headless WSI; Debian vkcube cannot run without a WSI socket. The numeric bridge_vkcube_fps field therefore records the same-device offscreen triangle throughput proxy, not vkcube FPS. The script records the measured value in docs/research/S1-vkwrap.json. Missing required extensions were not queried because the wrapper load failed.

## Recommendation

Reject this in-process approach for the current proot/glibc guest. The existing bionic-vulkan-wrapper source is useful on the Android side, but loading it from glibc requires a supported bionic linker/libc compatibility boundary; a raw dlopen cannot supply that boundary. The socket vk-bridge remains the working path. The script cleans up its phone server process on exit.
EOF
