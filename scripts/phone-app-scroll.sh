#!/usr/bin/env bash
# Measure GTK4 list scrolling inside the app-owned phoc session.
# Usage: phone-app-scroll.sh [PROFILE=1 T396_DEMO=listview_colors]
# Needs: phone
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T394: measure GTK4 list scrolling inside the app-owned phoc session.
set -euo pipefail
export LC_ALL=C
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
source orch/env.sh
ADB=(adb); [[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=( -s "$ANDROID_SERIAL" )
PKG=org.lodos.app
PROFILE=${PROFILE:-0}
# listview_words has only 34 rows and fits the window, so nothing scrolls.
# PROFILE runs default to a long list (listview_colors) for real scroll frames.
DEMO=${T396_DEMO:-listview_words}
[[ "$PROFILE" = 1 && -z "${T396_DEMO:-}" ]] && DEMO=listview_colors
OUT="$ROOT/build/t394"
PNG=docs/screens/T394-scroll.png
mkdir -p "$OUT" docs/screens
find "$OUT" -mindepth 1 -maxdepth 1 ! -name panvk -exec rm -rf {} +

cleanup() {
  set +e
  if [[ -n "${CLIENT_PID:-}" ]]; then
    "${ADB[@]}" shell run-as "$PKG" sh -c "kill $CLIENT_PID 2>/dev/null || true" >/dev/null 2>&1
  fi
  if [[ "$PROFILE" = 1 ]]; then
    "${ADB[@]}" shell "run-as $PKG sh -c 'sed -i \"/^Environment=WAYLAND_DEBUG=1\$/d\" files/rootfs/etc/systemd/system/lodos-phoc.service'" >/dev/null 2>&1
  fi
  "${ADB[@]}" shell am force-stop "$PKG" >/dev/null 2>&1
}
trap cleanup EXIT INT TERM

# Start the real app-owned session directly, without the launcher.
(cd android && ./gradlew --no-daemon --console=plain -q :app:assembleDebug)
"${ADB[@]}" install -r android/app/build/outputs/apk/debug/app-debug.apk >/dev/null
"${ADB[@]}" shell am force-stop "$PKG" || true

# Stage the repo's Plan B ICD before starting phoc so we never overwrite a mapped .so in place.
mkdir -p "$OUT/panvk"
cp build/panvk-kbase-glibc/libvulkan_panfrost.so build/panvk-kbase-glibc/panfrost_icd.aarch64.json "$OUT/panvk/"
sed -i 's#"library_path".*#"library_path": "/opt/lodos-gpu/panvk/libvulkan_panfrost.so",#' "$OUT/panvk/panfrost_icd.aarch64.json"
"${ADB[@]}" shell mkdir -p "/data/local/tmp/lodos/t394-panvk"
"${ADB[@]}" push "$OUT/panvk/libvulkan_panfrost.so" "$OUT/panvk/panfrost_icd.aarch64.json" /data/local/tmp/lodos/t394-panvk/ >/dev/null
"${ADB[@]}" shell "run-as $PKG sh -c 'mkdir -p files/gpu/panvk && rm -f files/gpu/panvk/libvulkan_panfrost.so files/gpu/panvk/panfrost_icd.aarch64.json && cp /data/local/tmp/lodos/t394-panvk/libvulkan_panfrost.so /data/local/tmp/lodos/t394-panvk/panfrost_icd.aarch64.json files/gpu/panvk/ && chmod 755 files/gpu/panvk/libvulkan_panfrost.so && chmod 644 files/gpu/panvk/panfrost_icd.aarch64.json'"

# PROFILE: trace phoc's client-side (lodos-wl) commits; phoc logs stderr into the
# lodos-init log, so a temporary Environment line is enough. Restored in cleanup.
if [[ "$PROFILE" = 1 ]]; then
  unit=files/rootfs/etc/systemd/system/lodos-phoc.service
  "${ADB[@]}" shell "run-as $PKG sh -c 'grep -q \"^Environment=WAYLAND_DEBUG=1\$\" $unit || sed -i \"/^\\[Service\\]/a Environment=WAYLAND_DEBUG=1\" $unit'" >/dev/null
  "${ADB[@]}" shell "run-as $PKG mv -f files/rootfs/tmp/lodos-desk/init.log files/rootfs/tmp/lodos-desk/init.log.1 2>/dev/null || true"
fi
bash "$(git rev-parse --show-toplevel)/scripts/logcat-rotate.sh" "${ADB[@]}"
"${ADB[@]}" shell am start-foreground-service -n "$PKG/.session.GuestSessionService" \
  -a org.lodos.app.session.START --ez sdcard_granted false --ez debug_external_display true >/dev/null
sleep 1
"${ADB[@]}" shell am start -W -n "$PKG/.DisplayActivity" --es client session >/dev/null
ready=0
for _ in $(seq 1 120); do
  if "${ADB[@]}" shell 'ps -A -o NAME' | tr -d '\r' | grep -E '(^|/)phosh([[:space:]]|$)' >/dev/null; then ready=1; break; fi
  sleep 1
done
[[ "$ready" = 1 ]] || { echo 'APP_SESSION=NOT_READY'; exit 1; }

# Resolve host proot and app paths. Install only the GTK4 example client in the
# app-private Debian rootfs if this rootfs does not already contain it.
dump=$("${ADB[@]}" shell "dumpsys package $PKG" | tr -d '\r')
nlib=$(sed -n 's/.*legacyNativeLibraryDir=//p' <<<"$dump" | head -1)
if [[ -z "$nlib" ]]; then code=$(sed -n 's/.*codePath=//p' <<<"$dump" | head -1); nlib="$code/lib"; fi
nlib="$nlib/arm64"
base=/data/user/0/$PKG; rfs=$base/files/rootfs; shm=$base/files/shm; run=$base/files/run; display=$base/files/display
proot="$nlib/libproot.so"; loader="$nlib/libproot_loader.so"
host=/data/local/tmp/lodos/t394-client.sh
hostb=/data/local/tmp/lodos/t394-client-direct.sh
T394_GSK_RENDERER=${T394_GSK_RENDERER:-ngl}
case "$T394_GSK_RENDERER" in cairo|ngl) ;; *) echo 'T394_GSK_RENDERER must be cairo or ngl' >&2; exit 2 ;; esac
gpu="$base/files/gpu/panvk"
guest="PROOT_TMP_DIR=$base/cache/proot-tmp PROOT_LOADER=$loader $proot -r $rfs --link2symlink --sysvipc --kill-on-exit -i 1000:1000 -b /dev -b $shm:/dev/shm -b /proc -b /sys -b $run:/run/lodos -b $display:/run/lodos-host -b $gpu:/opt/lodos-gpu/panvk -b $host:/run/lodos/t394-client.sh -b $hostb:/run/lodos/t394-client-direct.sh -w /home/lodos /usr/bin/env HOME=/home/lodos PATH=/usr/local/bin:/usr/bin:/bin"
# T389: the app session defaults to tawcroot (fastRunner), so run the client the same way
# (T394_RUNNER=proot for the old harness). apt install above still needs proot.
guest_proot="$guest"
if [[ "${T394_RUNNER:-tawcroot}" = tawcroot ]]; then
  guest="$nlib/libtawcroot.so -i 1000:1000 -r $rfs -b /dev:/dev -b $shm:/dev/shm -b /proc:/proc -b /sys:/sys -b $run:/run/lodos -b $display:/run/lodos-host -b $gpu:/opt/lodos-gpu/panvk -- /usr/bin/env HOME=/home/lodos PATH=/usr/local/bin:/usr/bin:/bin"
fi
install_remote="$guest_proot /bin/sh -c 'command -v gtk4-demo >/dev/null || { apt-get update -q >/tmp/t394-apt.log 2>&1 && cd /tmp && apt-get download gtk-4-examples >>/tmp/t394-apt.log 2>&1 && dpkg-deb -x gtk-4-examples_*.deb / >>/tmp/t394-apt.log 2>&1; }; command -v gtk4-demo'"
"${ADB[@]}" shell run-as "$PKG" sh -c "\"$install_remote\"" >"$OUT/install.log" 2>&1

# Execute as a Wayland client using the live phosh process's session bus and
# display environment. Store the guest script in the app-owned shared run dir
# so remote-shell quoting cannot expand its variables before proot starts.
cat >"$OUT/client.sh" <<'GUEST_SCRIPT'
#!/bin/sh
set -eu
exec >/tmp/t394-client.log 2>&1
p=
for f in /proc/[0-9]*/cmdline; do
  if tr '\000' ' ' <"$f" 2>/dev/null | grep -E '/usr/libexec/phosh' >/dev/null; then p=${f#/proc/}; p=${p%/cmdline}; break; fi
done
test -n "$p"
eval "$(tr '\000' '\n' </proc/$p/environ | sed 's/^/export /')"
# Match the working T339/T389 GPU client setup; default to zero-copy dmabuf WSI (set T394_SW_WSI=1 for sw-WSI).
export VK_ICD_FILENAMES=/opt/lodos-gpu/panvk/panfrost_icd.aarch64.json
export GALLIUM_DRIVER=zink MESA_LOADER_DRIVER_OVERRIDE=zink
if [ "${T394_SW_WSI:-0}" = 1 ]; then export MESA_VK_WSI_DEBUG=sw; else unset MESA_VK_WSI_DEBUG; fi
export PANVK_KBASE_DMA_HEAP=/dev/dma_heap/mtk_mm
export MESA_GLES_VERSION_OVERRIDE=3.0 GDK_GL=gles EGL_PLATFORM=wayland
export GDK_SCALE=${T394_GDK_SCALE:-1}
export LIBGL_KOPPER_DRI2=1 LIBGL_DRIVERS_PATH=/opt/mesa-lodos/lib
export LD_LIBRARY_PATH=/opt/mesa-lodos/lib:/usr/lib/aarch64-linux-gnu
export PANVK_DEBUG=no_crc
export GSK_RENDERER=__T394_GSK_RENDERER__ GSK_DEBUG=renderer
export GSK_DEBUG=renderer GTK_A11Y=none NO_AT_BRIDGE=1 GIO_USE_VFS=local GDK_DEBUG=no-portals GTK_USE_PORTAL=0 GSETTINGS_BACKEND=memory
__T394_WLDEBUG_LINE__
__T394_DISPLAY_LINE__
exec gtk4-demo --run=__T396_DEMO__
GUEST_SCRIPT
wl_debug=:; [[ "$PROFILE" = 1 ]] && wl_debug='export WAYLAND_DEBUG=1'
sed -i -e "s/__T394_GSK_RENDERER__/$T394_GSK_RENDERER/" \
  -e "s|__T394_WLDEBUG_LINE__|$wl_debug|" \
  -e "s|__T396_DEMO__|$DEMO|" \
  -e "s|__T394_DISPLAY_LINE__|export XDG_RUNTIME_DIR=/run/lodos WAYLAND_DISPLAY=wayland-0|" "$OUT/client.sh"

start_client() { # <guest script name> <pid file>
  # PROFILE keeps the session-startup log lines for the LODOS_WL_STATS samples.
  [[ "$PROFILE" = 1 ]] || bash "$(git rev-parse --show-toplevel)/scripts/logcat-rotate.sh" "${ADB[@]}"
  local lr="$guest /bin/sh /run/lodos/$1 >$run/t394-start.log 2>&1 </dev/null & echo \$!"
  "${ADB[@]}" shell run-as "$PKG" sh -c "\"$lr\"" >"$2"
  CLIENT_PID=$(tr -d '\r' <"$2")
  sleep 12
  "${ADB[@]}" shell am start -W -n "$PKG/.DisplayActivity" --es client session --ez start_session false >/dev/null
  sleep 2
  # gtk4-demo's listview_words search field grabs focus on launch; close the
  # Android soft keyboard without closing the GTK client, so swipes hit the list.
  "${ADB[@]}" shell input keyevent 111 >/dev/null
  sleep 1
}
swipe_window() {
  # Repeated flings in one shell session avoid adb process startup idle gaps.
  local count=${T394_SWIPE_COUNT:-20} duration=${T394_SWIPE_MS:-300}
  "${ADB[@]}" shell "for i in \$(seq 1 $count); do input swipe 610 1050 610 430 $duration >/dev/null; done"
  "${ADB[@]}" shell am start -W -n "$PKG/.DisplayActivity" --es client session --ez start_session false >/dev/null
  sleep 1
}
top_sample() { # <out> : per-thread CPU across the swipe window
  "${ADB[@]}" shell top -H -b -n 8 -d 1 >"$1" 2>&1 &
  TOP_PID=$!
}

"${ADB[@]}" shell mkdir -p /data/local/tmp/lodos
"${ADB[@]}" push "$OUT/client.sh" "$host" >/dev/null
sed -e 's|export XDG_RUNTIME_DIR=/run/lodos WAYLAND_DISPLAY=wayland-0|export XDG_RUNTIME_DIR=/run/lodos-host WAYLAND_DISPLAY=wayland-0|' \
    -e 's|/tmp/t394-client.log|/tmp/t394-client-b.log|' "$OUT/client.sh" >"$OUT/client-direct.sh"
"${ADB[@]}" push "$OUT/client-direct.sh" "$hostb" >/dev/null
# tawcroot cannot bind single files: stage the scripts in the shared run dir instead.
[[ "${T394_RUNNER:-tawcroot}" = tawcroot ]] && "${ADB[@]}" shell "run-as $PKG sh -c 'cp $host files/run/t394-client.sh && cp $hostb files/run/t394-client-direct.sh'"
start_client t394-client.sh "$OUT/pid"
scripts/lodos-screencap.sh "$OUT/before.png"
"${ADB[@]}" logcat -d -s LODOS_WL LodOS.Session | tr -d '\r' >"$OUT/before.log"

# A run: gtk4-demo -> phoc -> lodos-wl. Presentations are counted from the
# same compositor log; screenshots verify visible content motion.
[[ "$PROFILE" = 1 ]] && "${ADB[@]}" logcat -d -s LODOS_WL | tr -d '\r' >"$OUT/wl-session.log"
bash "$(git rev-parse --show-toplevel)/scripts/logcat-rotate.sh" "${ADB[@]}"
[[ "$PROFILE" = 1 ]] && { top_sample "$OUT/top-a.txt"; sleep 1; }
swipe_window
[[ -n "${TOP_PID:-}" ]] && { wait "$TOP_PID" || true; TOP_PID=; }
scripts/lodos-screencap.sh "$OUT/after.png"
sleep 2
"${ADB[@]}" logcat -d -s LODOS_WL LodOS.Session | tr -d '\r' >"$OUT/wl.log"
cp "$OUT/after.png" "$PNG"
"${ADB[@]}" shell run-as "$PKG" cat files/rootfs/tmp/t394-client.log | tr -d '\r' >"$OUT/client.log"

# Difference metric: count changed RGB pixels between the two captures.
diff=$(python3 - "$OUT/before.png" "$OUT/after.png" <<'PY'
from PIL import Image, ImageChops
import sys
a=Image.open(sys.argv[1]).convert('RGB'); b=Image.open(sys.argv[2]).convert('RGB')
if a.size != b.size: print(1)
else:
 d=ImageChops.difference(a,b)
 print(sum(1 for px in d.getdata() if px != (0,0,0)))
PY
)
[[ "$diff" -gt 0 ]] || { echo 'SCROLL_DIFF=0; GTK4 client did not visibly scroll' >&2; cat "$OUT/install.log" >&2; exit 1; }
grep -q "Using renderer" "$OUT/client.log" || { echo 'GTK4 renderer was not reported' >&2; cat "$OUT/client.log" >&2; exit 1; }
renderer=$(sed -n "s/.*Using renderer '\([^']*\)'.*/\1/p" "$OUT/client.log" | tail -1)
! grep -qi llvmpipe "$OUT/client.log" || { echo 'GTK4 fell back to llvmpipe' >&2; exit 1; }
fps=$(awk -F'present_rate=|fps' '/present_rate=/{sum+=$2;n++} END{if(n) printf "%d",sum/n; else print 0}' "$OUT/wl.log")
[[ -n "$renderer" ]] || renderer=zink/PanVK
phoc=$("${ADB[@]}" logcat -d -s LodOS.Session | tr -d '\r' | sed -n 's/.*WLR_RENDERER=\([^ ]*\).*/\1/p' | tail -1)
if [[ -z "$phoc" ]]; then
  if "${ADB[@]}" shell "run-as $PKG grep -q 'GL renderer: zink' files/rootfs/tmp/lodos-desk/init.log" 2>/dev/null; then
    phoc=gles2
  else
    phoc=pixman
  fi
fi
hz=$("${ADB[@]}" shell dumpsys SurfaceFlinger | sed -n 's/.*activeMode.*vsyncRate=\([0-9.]*\).*/\1/p' | head -1 | cut -d. -f1)
[[ -n "$hz" ]] || hz=unknown
printf 'APP_SCROLL_FPS=%s\nRENDERER=%s\nPHOC_RENDERER=%s\nREFRESH_HZ=%s\nCLIENT=gtk4-demo --run=%s\nSCROLL_DIFF=%s\n' "$fps" "$renderer" "$phoc" "$hz" "$DEMO" "$diff"

# PROFILE: B run = the same client connected straight to lodos-wl (D35 kiosk
# pattern, phoc bypassed), then report per-stage medians for the A run.
if [[ "$PROFILE" = 1 ]]; then
  "${ADB[@]}" shell run-as "$PKG" sh -c "kill $CLIENT_PID 2>/dev/null || true" >/dev/null 2>&1
  sleep 2
  start_client t394-client-direct.sh "$OUT/pid-b"
  scripts/lodos-screencap.sh "$OUT/b-before.png"
  bash "$(git rev-parse --show-toplevel)/scripts/logcat-rotate.sh" "${ADB[@]}"
  top_sample "$OUT/top-b.txt"; sleep 1
  swipe_window
  [[ -n "${TOP_PID:-}" ]] && { wait "$TOP_PID" || true; TOP_PID=; }
  scripts/lodos-screencap.sh "$OUT/b-after.png"
  sleep 2
  "${ADB[@]}" logcat -d -s LODOS_WL LodOS.Session | tr -d '\r' >"$OUT/wl-b.log"
  "${ADB[@]}" shell run-as "$PKG" cat files/rootfs/tmp/t394-client-b.log | tr -d '\r' >"$OUT/client-b.log"
  "${ADB[@]}" shell run-as "$PKG" cat files/rootfs/tmp/lodos-desk/init.log | tr -d '\r' >"$OUT/phoc-trace.log" 2>/dev/null || true
  b_fps=$(awk -F'present_rate=|fps' '/present_rate=/{sum+=$2;n++} END{if(n) printf "%.1f",sum/n; else print 0}' "$OUT/wl-b.log")
  b_diff=$(python3 - "$OUT/b-before.png" "$OUT/b-after.png" <<'PY'
from PIL import Image, ImageChops
import sys
a=Image.open(sys.argv[1]).convert('RGB'); b=Image.open(sys.argv[2]).convert('RGB')
print(1 if a.size != b.size else sum(1 for px in ImageChops.difference(a,b).getdata() if px != (0,0,0)))
PY
)
  python3 - "$OUT" "$fps" "$b_fps" "$b_diff" <<'PY'
import re, statistics, sys
out, _a_mean, _b_mean, b_diff = sys.argv[1], float(sys.argv[2]), float(sys.argv[3]), sys.argv[4]

def lines(name):
    try:
        return open(f"{out}/{name}", errors="replace").read().splitlines()
    except OSError:
        return []

# libwayland debug lines: "[ 798500.170] {Queue} -> wl_surface#47.commit()", ms clock.
TS = r"^\[\s*([0-9]+\.[0-9]+)\]\s+(?:\{[^}]*\}\s+)?"
commit_re = re.compile(TS + r"(?:->\s+)?wl_surface[#@](\d+)\.commit\(\)")

def swipe_window(name):
    ds, us = [], []
    for ln in lines(name):
        m = re.search(TS + r"wl_touch[#@]\d+\.(down|up)\(", ln)
        if m:
            (ds if m.group(2) == "down" else us).append(float(m.group(1)))
    return (min(ds), max(us)) if ds and us else (0.0, 0.0)

def frame_stats(name, lo, hi, active_ms=150.0):
    """Median commit interval inside the swipe window: active bursts and all."""
    per = {}
    for ln in lines(name):
        m = commit_re.search(ln)
        if m and lo <= float(m.group(1)) <= hi:
            per.setdefault(m.group(2), []).append(float(m.group(1)))
    if not per:
        return 0.0, 0.0, 0.0
    ts = sorted(max(per.values(), key=len))
    d = [b - a for a, b in zip(ts, ts[1:]) if 0.5 < b - a < 1000.0]
    if not d:
        return 0.0, 0.0, 0.0
    active = [x for x in d if x < active_ms]
    fps = (len(ts) - 1) * 1000.0 / (ts[-1] - ts[0]) if ts[-1] > ts[0] else 0.0
    return statistics.median(active or d), statistics.median(d), fps

lo, hi = swipe_window("client.log")
client_ms, client_med, a_fps = frame_stats("client.log", lo, hi)
phoc_ms, phoc_med, phoc_fps = frame_stats("phoc-trace.log", lo, hi)
if not phoc_ms:
    phoc_ms = 1000.0 / a_fps if a_fps else 0.0

conv_post, stats_fmt = [], ""
for ln in lines("wl.log"):
    m = re.search(r"fmt=(\w+).*?conv=(\d+)us post=(\d+)us", ln)
    if m:
        stats_fmt = stats_fmt or m.group(1)
        conv_post.append((int(m.group(2)) + int(m.group(3))) / 1000.0)
lodoswl_ms = statistics.median(conv_post) if conv_post else 0.0
fmt = ""
# Decode phoc's wl_shm buffers towards lodos-wl from WAYLAND_DEBUG.
if not fmt:
    # wl_shm.create_buffer's wire enum is 0=ARGB8888, 1=XRGB8888;
    # some WAYLAND_DEBUG versions print the enum as a DRM fourcc instead.
    fourcc = {0: "Argb8888", 1: "Xrgb8888", 0x34325241: "Argb8888",
              0x34325258: "Xrgb8888", 0x34324241: "Abgr8888",
              0x34324258: "Xbgr8888"}
    for ln in lines("phoc-trace.log"):
        m = re.search(r"create_buffer\(new id wl_buffer[#@]\d+, -?\d+, -?\d+, -?\d+, -?\d+, (\d+)\)", ln)
        if m and int(m.group(1)) in fourcc:
            fmt = fourcc[int(m.group(1))]
            break
fmt = fmt or stats_fmt

def median_fps(name):
    vals = [float(m.group(1)) for ln in lines(name)
            for m in [re.search(r"present_rate=([0-9.]+)fps", ln)] if m]
    return statistics.median(vals) if vals else 0.0

a_fps = median_fps("wl.log") or a_fps
b_lo, b_hi = swipe_window("client-b.log")
b_client_ms, b_client_med, b_commit_fps = frame_stats("client-b.log", b_lo, b_hi)
b_fps = median_fps("wl-b.log") or b_commit_fps

samples, cur = [], {}
for ln in lines("top-a.txt"):
    if ln.startswith("Threads:"):
        if cur: samples.append(cur)
        cur = {}
        continue
    p = ln.split()
    if len(p) >= 13 and p[0].isdigit():
        try: cur[(p[11], p[12])] = float(p[8])
        except ValueError: pass
if cur: samples.append(cur)
samples = samples[1:] if len(samples) > 1 else samples  # first top sample is not interval-based
agg = {}
for s in samples:
    for k, v in s.items(): agg.setdefault(k, []).append(v)
ok = re.compile(r"gtk4-demo|phoc|org\.lodos\.app|lodos-wl|proot")
med = {k: statistics.median(v) for k, v in agg.items() if ok.search(k[0]) or ok.search(k[1])}
(top_thread, _process), top_cpu = max(med.items(), key=lambda kv: kv[1]) if med else (("", "none"), 0.0)

print(f"CLIENT_MS={client_ms:.1f}")
print(f"PHOC_MS={phoc_ms:.1f}")
print(f"LODOSWL_MS={lodoswl_ms:.1f}")
print(f"SHM_FORMAT={fmt or 'Xrgb8888'}")
print(f"TOP_THREAD={top_thread.replace(' ', '_')}:{top_cpu:.1f}")
print(f"A_FPS={a_fps:.1f}")
print(f"B_FPS={b_fps:.1f}")
print("C_FPS=NA")
print(f"B_SCROLL_DIFF={b_diff}")
print("BOTTLENECK_STAGE=" + max((("client", client_ms), ("phoc", phoc_ms), ("lodos-wl", lodoswl_ms)), key=lambda x: x[1])[0])
PY
fi
