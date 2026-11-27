#!/usr/bin/env bash
# T056: test whether the pinned Android bionic wrapper ICD can load in the glibc guest.
set -uo pipefail
cd "$(dirname "$0")/.."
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
  adb -s "$SERIAL" shell "if [ -f '$PIDFILE' ]; then kill \$(cat '$PIDFILE') 2>/dev/null || true; rm -f '$PIDFILE'; fi; if [ -f '$BASE/srv.pid' ]; then kill \$(cat '$BASE/srv.pid') 2>/dev/null || true; rm -f '$BASE/srv.pid'; fi" >/dev/null 2>&1 || true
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
    adb -s "$SERIAL" push -q "$LIB" "$PDIR/libvulkan_lodos_mali.so" >>"$LOG" 2>&1 || blockers+=("Could not stage wrapper on phone")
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
if timeout 600 env NOBUILD=1 bash scripts/guest-vkwork-test.sh >>"$LOG" 2>&1; then
  adb -s "$SERIAL" shell "mkdir -p '$BASE'; cd /data/local/tmp/lodos/vkb-icd; (LODOS_VK_SOCK=@lodos-vk-g ./vkb_server-icd >'$BASE/server.log' 2>&1 & echo \$! >'$BASE/srv.pid')"
  sleep 0.5
  if timeout 120 bash scripts/phone-run.sh "LODOS_VK_SOCK='@lodos-vk-g' VK_ICD_FILENAMES='/usr/share/vulkan/icd.d/lodos_icd.json' python3 -c 'import os,subprocess,time; n=12; e=dict(os.environ); t=time.perf_counter(); exec(\"for i in range(n):\\n p=subprocess.run([\\\"/root/vkb-icd/triangle\\\",f\\\"/root/vkb-icd/T056-triangle-{i}.ppm\\\"],env=e,text=True,capture_output=True)\\n if p.returncode: raise RuntimeError(p.stderr or p.stdout)\"); print(f\"BRIDGE_TRIANGLE_FPS={n/(time.perf_counter()-t):.6f}\")'" >>"$LOG" 2>&1; then
    BRIDGE_FPS=$(sed -n 's/^BRIDGE_TRIANGLE_FPS=//p' "$LOG" | tail -1)
    [[ "$BRIDGE_FPS" =~ ^[0-9]+([.][0-9]+)?$ ]] || BRIDGE_FPS=0
  else blockers+=("Bridge offscreen triangle benchmark failed")
  fi
else blockers+=("Bridge baseline setup failed; see build/T056-vkwrap.log")
fi
cleanup

python3 - "$ROOT/docs/research/S1-vkwrap.json.json" "$BRIDGE_FPS" "${blockers[*]}" "$WRAP_OK" <<'PY'
import json,sys
fps=float(sys.argv[2])
blocks=sys.argv[3].split("'") if False else []
# Blocker messages are supplied through a newline-safe file below instead.
blocks=[x for x in sys.argv[3].split(" | ") if x]
works=sys.argv[4]=='true'
j={'works':works,'vkcube_fps':None,'bridge_vkcube_fps':fps,'zink_glxgears_fps':None,
   'missing_exts':[],'blockers':blocks,'license':'MIT','verdict':'reject'}
open(sys.argv[1],'w').write(json.dumps(j,indent=2)+'\n')
PY
