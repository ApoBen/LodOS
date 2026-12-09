#!/usr/bin/env bash
# Phone GPU crash ladder (vulkaninfo->vkcube->eglinfo->glmark2) + gdb backtrace of first crash.
# Usage: scripts/phone-gpu-ladder.sh  (env: ANDROID_SERIAL; LODOS_WLR_AHB/LODOS_AHB_DMAHEAP/PANVK_BUILD)
# Needs: phone gpu
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T340: Phone GPU crash ladder (vulkaninfo -> vkcube -> vkcube sw-WSI -> eglinfo zink -> glmark2)
# in one NODRM phoc + headless lodos-wl session, plus gdb backtrace (with LD_PRELOAD fallback)
# for the first crashing step. Uses ANDROID_SERIAL only (via phone-guest-lib.sh).
set -euo pipefail
export LC_ALL=C
AHB=${LODOS_WLR_AHB:-1}
source "$(dirname "$0")/phone-guest-lib.sh"

# Same PanVK-kbase install + dma-heap env as T316 a3 (phone-gpu-client.sh).
PANVK_BUILD=${PANVK_BUILD:-build/panvk-kbase-glibc} bash scripts/phone-guest-panvk.sh

W=${PHONE_PHOC_W:-720}; H=${PHONE_PHOC_H:-1600}
HOST=/data/local/tmp/lodos/phone-phosh; RUN=$HOST/run
GT=/tmp/lodos-t340; GTH=$RFS$GT
HEAP=${LODOS_AHB_DMAHEAP:-mtk_mm}
EXTRA_BINDS="-b $RUN:/run/host-xdg"; export EXTRA_BINDS
OUT=build/t340
mkdir -p "$OUT"
rm -f "$OUT"/*

[ -f build/rs/arm64/lodos-wl ] || { echo 'build/rs/arm64/lodos-wl missing: bash scripts/build-rs.sh native/lodos-wl --features headless' >&2; exit 1; }
[ -s build/u2a/libunix2abstract.so ] || { echo 'build/u2a/libunix2abstract.so missing (T043)' >&2; exit 1; }

PID_WL=; GPID=
cleanup() {
  set +e
  [ -z "$PID_WL" ] || "${ADB[@]}" shell "kill $PID_WL" >/dev/null 2>&1
  [ -z "$GPID" ] || guest "kill \$(cat $GT/phoc.pid 2>/dev/null) 2>/dev/null; true" >/dev/null 2>&1
  [ -z "$GPID" ] || { sleep 1; kill "$GPID" 2>/dev/null; wait "$GPID" 2>/dev/null; }
}
trap cleanup EXIT INT TERM

# 1. Guest prerequisites (idempotent): patched wlroots, Mesa EGL/zink, u2a shim, client tools + gdb.
bash scripts/phone-wlroots-build.sh
bash scripts/phone-mesa-egl-build.sh
"${ADB[@]}" shell "mkdir -p $HOST/bin $RUN $GTH $RFS/usr/local/lib/lodos && chmod 700 $RUN"
guest 'export DEBIAN_FRONTEND=noninteractive
need=""
for p in libwayland-client0 vulkan-tools mesa-utils mesa-utils-bin gdb glmark2-es2-wayland; do
  dpkg -s "$p" >/dev/null 2>&1 || need="$need $p"
done
if [ -n "$need" ]; then
  apt-get update -q >/dev/null
  apt-get install -y -q --no-install-recommends $need >/dev/null
fi' >/dev/null
"${ADB[@]}" push build/u2a/libunix2abstract.so "$RFS/usr/local/lib/lodos/libunix2abstract.so" >/dev/null
"${ADB[@]}" shell "chmod 755 $RFS/usr/local/lib/lodos/libunix2abstract.so"

# Tiny LD_PRELOAD fallback crash handler (used only if gdb cannot attach under proot).
cat > "$OUT/crashbt.c" <<'EOF'
#define _GNU_SOURCE
#include <dlfcn.h>
#include <execinfo.h>
#include <fcntl.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ucontext.h>
#include <unistd.h>

static void crash_handler(int sig, siginfo_t *si, void *uctx) {
    const char *path = getenv("LODOS_CRASH_BT_FILE");
    int fd = path ? open(path, O_WRONLY | O_CREAT | O_TRUNC, 0644) : 2;
    if (fd < 0) fd = 2;
    char buf[512];
    int len = snprintf(buf, sizeof(buf), "SIGNAL %d addr=%p\n", sig, si ? si->si_addr : NULL);
    if (len > 0) (void)write(fd, buf, (size_t)len);

    void *addrs[32];
    int n = 0;
#if defined(__aarch64__)
    if (uctx) {
        ucontext_t *uc = (ucontext_t *)uctx;
        addrs[n++] = (void *)(uintptr_t)uc->uc_mcontext.pc;
        if (uc->uc_mcontext.regs[30])
            addrs[n++] = (void *)(uintptr_t)uc->uc_mcontext.regs[30];
    }
#endif
    void *bt[32];
    int bn = backtrace(bt, 32);
    for (int i = 0; i < bn && n < 32; i++) {
        if (n > 0 && bt[i] == addrs[0]) continue;
        addrs[n++] = bt[i];
    }
    for (int i = 0; i < n; i++) {
        Dl_info info;
        memset(&info, 0, sizeof(info));
        if (dladdr(addrs[i], &info)) {
            uintptr_t off = (uintptr_t)addrs[i] - (uintptr_t)info.dli_fbase;
            len = snprintf(buf, sizeof(buf), "RAW #%d %p %s +0x%lx %s\n",
                           i, addrs[i],
                           info.dli_fname ? info.dli_fname : "?",
                           (unsigned long)off,
                           info.dli_sname ? info.dli_sname : "??");
        } else {
            len = snprintf(buf, sizeof(buf), "RAW #%d %p ? +0x0 ??\n", i, addrs[i]);
        }
        if (len > 0) (void)write(fd, buf, (size_t)len);
    }
    backtrace_symbols_fd(addrs, n, fd);
    if (fd != 2) close(fd);
    _exit(128 + sig);
}

__attribute__((constructor))
static void install_crash_handler(void) {
    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_sigaction = crash_handler;
    sa.sa_flags = SA_SIGINFO | SA_RESETHAND;
    sigemptyset(&sa.sa_mask);
    int sigs[] = {SIGSEGV, SIGABRT, SIGBUS, SIGILL, SIGFPE};
    for (size_t i = 0; i < sizeof(sigs) / sizeof(sigs[0]); i++) {
        sigaction(sigs[i], &sa, NULL);
    }
}
EOF
"${ADB[@]}" push "$OUT/crashbt.c" "$GTH/crashbt.c" >/dev/null
guest "gcc -shared -fPIC -O2 -o $GT/libcrashbt.so $GT/crashbt.c -ldl" >/dev/null

# 2. Host: headless lodos-wl (same setup as scripts/phone-gpu-client.sh).
"${ADB[@]}" shell am force-stop org.lodos.app >/dev/null 2>&1 || true
sleep 2
"${ADB[@]}" shell "rm -f $RUN/lodos-wl $RUN/lodos-wl.lock $RUN/lodos-wl.log $RUN/lodos-wl.pid"
"${ADB[@]}" push build/rs/arm64/lodos-wl "$HOST/bin/lodos-wl" >/dev/null
"${ADB[@]}" shell "chmod 755 $HOST/bin/lodos-wl; XKB_CONFIG_ROOT=$RFS/usr/share/X11/xkb LODOS_WL_NO_DMABUF=1 LODOS_WL_WIDTH=$W LODOS_WL_HEIGHT=$H LODOS_AHB_WSI_SOCK=@/run/host-xdg/ahb.sock LODOS_AHB_DMAHEAP=$HEAP nohup $HOST/bin/lodos-wl $RUN/lodos-wl >$RUN/lodos-wl.log 2>&1 </dev/null & echo \$! >$RUN/lodos-wl.pid"
for _ in $(seq 50); do "${ADB[@]}" shell "grep -q 'listening on abstract @lodos-lodos-wl' $RUN/lodos-wl.log" 2>/dev/null && break; sleep .1; done
PID_WL=$("${ADB[@]}" shell "cat $RUN/lodos-wl.pid" | tr -d '\r')
"${ADB[@]}" shell "kill -0 $PID_WL" || { echo 'lodos-wl did not start' >&2; exit 1; }

# 3. Guest session: phoc -E ladder.sh.
printf '[core]\nxwayland=false\n\n[output:WL-1]\nmode=%dx%d\nscale=1\n' "$W" "$H" > "$OUT/phoc.ini"
"${ADB[@]}" push "$OUT/phoc.ini" "$GTH/phoc.ini" >/dev/null

cat > "$OUT/ladder.sh" <<'EOS'
#!/bin/sh
GT=/tmp/lodos-t340
U2A=/usr/local/lib/lodos/libunix2abstract.so
ICD=/opt/lodos-gpu/panvk/panfrost_icd.aarch64.json

unset EGL_PLATFORM GALLIUM_DRIVER MESA_LOADER_DRIVER_OVERRIDE LIBGL_KOPPER_DRI2 LIBGL_DRIVERS_PATH MESA_VK_WSI_DEBUG
FIRST_CRASH=none

classify_rc() {
  rc=$1
  if [ "$rc" -eq 0 ]; then
    echo ok
  elif [ "$rc" -eq 124 ]; then
    echo fail
  elif [ "$rc" -ge 129 ] && [ "$rc" -ne 137 ] && [ "$rc" -ne 143 ]; then
    echo crash
  else
    echo fail
  fi
}

run_step() {
  step=$1; mode=$2; shift 2
  log="$GT/step_${step}.log"
  if [ "$mode" = panvk ]; then
    timeout 30s env \
      -u EGL_PLATFORM -u GALLIUM_DRIVER -u MESA_LOADER_DRIVER_OVERRIDE \
      -u LIBGL_KOPPER_DRI2 -u LIBGL_DRIVERS_PATH -u MESA_VK_WSI_DEBUG \
      VK_ICD_FILENAMES="$ICD" \
      LD_LIBRARY_PATH=/usr/lib/aarch64-linux-gnu \
      "$@" >"$log" 2>&1
    rc=$?
  elif [ "$mode" = panvk_sw ]; then
    timeout 30s env \
      -u EGL_PLATFORM -u GALLIUM_DRIVER -u MESA_LOADER_DRIVER_OVERRIDE \
      -u LIBGL_KOPPER_DRI2 -u LIBGL_DRIVERS_PATH \
      VK_ICD_FILENAMES="$ICD" \
      MESA_VK_WSI_DEBUG=sw \
      LD_LIBRARY_PATH=/usr/lib/aarch64-linux-gnu \
      "$@" >"$log" 2>&1
    rc=$?
  else
    timeout 30s env \
      -u MESA_VK_WSI_DEBUG \
      VK_ICD_FILENAMES="$ICD" \
      GALLIUM_DRIVER=zink \
      MESA_LOADER_DRIVER_OVERRIDE=zink \
      EGL_PLATFORM=wayland \
      LIBGL_KOPPER_DRI2=1 \
      LD_LIBRARY_PATH=/opt/mesa-lodos/lib:/usr/lib/aarch64-linux-gnu \
      LIBGL_DRIVERS_PATH=/opt/mesa-lodos/lib \
      "$@" >"$log" 2>&1
    rc=$?
  fi
  st=$(classify_rc "$rc")
  echo "$st $rc" > "$GT/step_${step}.rc"
  echo "T340_STEP_${step}=${st} rc=${rc}"
  if [ "$st" = crash ] && [ "$FIRST_CRASH" = none ]; then
    FIRST_CRASH=$step
  fi
}

echo "T340_LADDER_START"
run_step a panvk vulkaninfo --summary
run_step b panvk vkcube --wsi wayland --c 60
run_step c panvk_sw vkcube --wsi wayland --c 60
run_step d zink eglinfo -B
run_step e zink glmark2-es2-wayland -b build:duration=3
echo "$FIRST_CRASH" > "$GT/first_crash.txt"
echo "T340_FIRST_CRASH=$FIRST_CRASH"

if [ "$FIRST_CRASH" != none ]; then
  case "$FIRST_CRASH" in
    a) mode=panvk; set -- vulkaninfo --summary ;;
    b) mode=panvk; set -- vkcube --wsi wayland --c 60 ;;
    c) mode=panvk_sw; set -- vkcube --wsi wayland --c 60 ;;
    d) mode=zink; set -- eglinfo -B ;;
    e) mode=zink; set -- glmark2-es2-wayland -b build:duration=3 ;;
  esac

  echo "T340_GDB_START step=$FIRST_CRASH"
  # Run gdb itself without LD_PRELOAD, setting LD_PRELOAD only for the inferior.
  if [ "$mode" = panvk ]; then
    timeout 45s env -u LD_PRELOAD \
      -u EGL_PLATFORM -u GALLIUM_DRIVER -u MESA_LOADER_DRIVER_OVERRIDE \
      -u LIBGL_KOPPER_DRI2 -u LIBGL_DRIVERS_PATH -u MESA_VK_WSI_DEBUG \
      VK_ICD_FILENAMES="$ICD" \
      LD_LIBRARY_PATH=/usr/lib/aarch64-linux-gnu \
      gdb -batch \
        -ex 'set pagination off' \
        -ex "set environment LD_PRELOAD $U2A" \
        -ex run -ex 'bt 20' -ex 'info sharedlibrary' \
        --args "$@" >"$GT/gdb.log" 2>&1 || true
  elif [ "$mode" = panvk_sw ]; then
    timeout 45s env -u LD_PRELOAD \
      -u EGL_PLATFORM -u GALLIUM_DRIVER -u MESA_LOADER_DRIVER_OVERRIDE \
      -u LIBGL_KOPPER_DRI2 -u LIBGL_DRIVERS_PATH \
      VK_ICD_FILENAMES="$ICD" \
      MESA_VK_WSI_DEBUG=sw \
      LD_LIBRARY_PATH=/usr/lib/aarch64-linux-gnu \
      gdb -batch \
        -ex 'set pagination off' \
        -ex "set environment LD_PRELOAD $U2A" \
        -ex run -ex 'bt 20' -ex 'info sharedlibrary' \
        --args "$@" >"$GT/gdb.log" 2>&1 || true
  else
    timeout 45s env -u LD_PRELOAD \
      -u MESA_VK_WSI_DEBUG \
      VK_ICD_FILENAMES="$ICD" \
      GALLIUM_DRIVER=zink \
      MESA_LOADER_DRIVER_OVERRIDE=zink \
      EGL_PLATFORM=wayland \
      LIBGL_KOPPER_DRI2=1 \
      LD_LIBRARY_PATH=/opt/mesa-lodos/lib:/usr/lib/aarch64-linux-gnu \
      LIBGL_DRIVERS_PATH=/opt/mesa-lodos/lib \
      gdb -batch \
        -ex 'set pagination off' \
        -ex "set environment LD_PRELOAD $U2A" \
        -ex run -ex 'bt 20' -ex 'info sharedlibrary' \
        --args "$@" >"$GT/gdb.log" 2>&1 || true
  fi

  # Fallback if gdb did not capture a backtrace (#0 ...).
  if ! grep -q '^#0 ' "$GT/gdb.log" 2>/dev/null; then
    echo "T340_GDB_FALLBACK_PRELOAD"
    if [ "$mode" = panvk ]; then
      timeout 30s env \
        -u EGL_PLATFORM -u GALLIUM_DRIVER -u MESA_LOADER_DRIVER_OVERRIDE \
        -u LIBGL_KOPPER_DRI2 -u LIBGL_DRIVERS_PATH -u MESA_VK_WSI_DEBUG \
        VK_ICD_FILENAMES="$ICD" \
        LD_LIBRARY_PATH=/usr/lib/aarch64-linux-gnu \
        LODOS_CRASH_BT_FILE="$GT/crash_raw.txt" \
        LD_PRELOAD="$GT/libcrashbt.so:$U2A" \
        "$@" >"$GT/fallback.log" 2>&1 || true
    elif [ "$mode" = panvk_sw ]; then
      timeout 30s env \
        -u EGL_PLATFORM -u GALLIUM_DRIVER -u MESA_LOADER_DRIVER_OVERRIDE \
        -u LIBGL_KOPPER_DRI2 -u LIBGL_DRIVERS_PATH \
        VK_ICD_FILENAMES="$ICD" \
        MESA_VK_WSI_DEBUG=sw \
        LD_LIBRARY_PATH=/usr/lib/aarch64-linux-gnu \
        LODOS_CRASH_BT_FILE="$GT/crash_raw.txt" \
        LD_PRELOAD="$GT/libcrashbt.so:$U2A" \
        "$@" >"$GT/fallback.log" 2>&1 || true
    else
      timeout 30s env \
        -u MESA_VK_WSI_DEBUG \
        VK_ICD_FILENAMES="$ICD" \
        GALLIUM_DRIVER=zink \
        MESA_LOADER_DRIVER_OVERRIDE=zink \
        EGL_PLATFORM=wayland \
        LIBGL_KOPPER_DRI2=1 \
        LD_LIBRARY_PATH=/opt/mesa-lodos/lib:/usr/lib/aarch64-linux-gnu \
        LIBGL_DRIVERS_PATH=/opt/mesa-lodos/lib \
        LODOS_CRASH_BT_FILE="$GT/crash_raw.txt" \
        LD_PRELOAD="$GT/libcrashbt.so:$U2A" \
        "$@" >"$GT/fallback.log" 2>&1 || true
    fi
  fi
fi

echo "T340_LADDER_DONE"
exec sleep 100000
EOS

cat > "$OUT/session.sh" <<EOS
#!/bin/sh
echo \$\$ > $GT/phoc.pid
export XDG_RUNTIME_DIR=/run/host-xdg WAYLAND_DISPLAY=lodos-wl
export WLR_BACKENDS=wayland WLR_NO_HARDWARE_CURSORS=1 WLR_RENDERER=gles2 LODOS_WLR_NODRM=1 WLR_RENDERER_ALLOW_SOFTWARE=1
export LODOS_WLR_AHB=$AHB LODOS_AHB_WSI_SOCK=/run/host-xdg/ahb.sock
export GALLIUM_DRIVER=zink MESA_LOADER_DRIVER_OVERRIDE=zink VK_ICD_FILENAMES=/opt/lodos-gpu/panvk/panfrost_icd.aarch64.json EGL_PLATFORM=surfaceless PANVK_KBASE_DMA_HEAP=/dev/dma_heap/$HEAP
export LODOS_U2A_PREFIX=/run/host-xdg LD_PRELOAD=/usr/local/lib/lodos/libunix2abstract.so
export LD_LIBRARY_PATH=/opt/wlr-lodos/lib:/usr/lib/aarch64-linux-gnu G_MESSAGES_DEBUG=all WLR_DEBUG=1
exec phoc -C $GT/phoc.ini -E $GT/ladder.sh
EOS

"${ADB[@]}" push "$OUT/ladder.sh" "$GTH/ladder.sh" >/dev/null
"${ADB[@]}" push "$OUT/session.sh" "$GTH/session.sh" >/dev/null
"${ADB[@]}" shell "chmod 755 $GTH/ladder.sh $GTH/session.sh; rm -f $GTH/phoc.log $GTH/step_*.log $GTH/step_*.rc $GTH/gdb.log $GTH/crash_raw.txt $GTH/first_crash.txt"

guest "cd /tmp && exec $GT/session.sh >$GT/phoc.log 2>&1" &
GPID=$!

phoc_log() { "${ADB[@]}" shell "cat $GTH/phoc.log 2>/dev/null" | tr -d '\r'; }
for _ in $(seq 300); do
  S=$(phoc_log || true)
  grep -q 'T340_LADDER_DONE' <<<"$S" && break
  kill -0 "$GPID" 2>/dev/null || break
  sleep 1
done
sleep 1

phoc_log > "$OUT/phoc.log" || true
"${ADB[@]}" shell "cat $RUN/lodos-wl.log" > "$OUT/wl.log" 2>/dev/null || true
for f in first_crash.txt gdb.log crash_raw.txt fallback.log step_a.log step_b.log step_c.log step_d.log step_e.log step_a.rc step_b.rc step_c.rc step_d.rc step_e.rc; do
  "${ADB[@]}" pull "$GTH/$f" "$OUT/$f" >/dev/null 2>&1 || true
done

# 4. Parse step statuses, renderer strings, and backtrace.
python3 - "$OUT" <<'PY'
import os, re, sys

out_dir = sys.argv[1]

def read_text(name):
    p = os.path.join(out_dir, name)
    if not os.path.exists(p):
        return ""
    with open(p, "r", errors="replace") as f:
        return f.read()

def extract_renderer(step, txt):
    if step == "a":
        m = re.search(r"deviceName\s*=\s*(.+)", txt)
        if m:
            return m.group(1).strip()
    elif step in ("b", "c"):
        m = re.search(r"Selected GPU \d+:\s*([^\n]+)", txt)
        if m:
            return m.group(1).strip()
    elif step == "d":
        # Prefer Wayland platform section if present
        sec = txt
        m_wl = re.search(r"Wayland platform:(.*?)(?:\n[A-Z][A-Za-z0-9 ]+ platform:|\Z)", txt, re.S)
        if m_wl:
            sec = m_wl.group(1)
        for pat in (
            r"OpenGL ES profile renderer:\s*(.+)",
            r"OpenGL core profile renderer:\s*(.+)",
            r"OpenGL compatibility profile renderer:\s*(.+)",
            r"OpenGL renderer:\s*(.+)",
        ):
            m = re.search(pat, sec)
            if m:
                return m.group(1).strip()
        for pat in (
            r"OpenGL ES profile renderer:\s*(.+)",
            r"OpenGL core profile renderer:\s*(.+)",
            r"OpenGL renderer:\s*(.+)",
        ):
            m = re.search(pat, txt)
            if m:
                return m.group(1).strip()
    elif step == "e":
        m = re.search(r"GL_RENDERER:\s*(.+)", txt)
        if m:
            return m.group(1).strip()
    return "none"

for s in ("a", "b", "c", "d", "e"):
    rc_txt = read_text(f"step_{s}.rc").strip().split()
    st = rc_txt[0] if len(rc_txt) >= 1 else "fail"
    rc = rc_txt[1] if len(rc_txt) >= 2 else "1"
    log_txt = read_text(f"step_{s}.log")
    rend = extract_renderer(s, log_txt)
    print(f"STEP_{s}={st} rc={rc}")
    print(f"RENDERER_{s}={rend}")

fc = read_text("first_crash.txt").strip() or "none"
print(f"FIRST_CRASH={fc}")

if fc != "none":
    gdb_txt = read_text("gdb.log")
    # Build address -> shared library map from 'info sharedlibrary'
    shlibs = []
    for line in gdb_txt.splitlines():
        m = re.match(r"^\s*0x([0-9a-fA-F]+)\s+0x([0-9a-fA-F]+)\s+\S+(?:\s+\(\*\))?\s+(.+?)\s*$", line)
        if m:
            lo, hi, path = int(m.group(1), 16), int(m.group(2), 16), m.group(3).strip()
            shlibs.append((lo, hi, os.path.basename(path)))

    def lib_for_addr(addr_hex):
        if not addr_hex:
            return None
        try:
            a = int(addr_hex, 16)
        except ValueError:
            return None
        for lo, hi, base in shlibs:
            if lo <= a <= hi:
                return base
        return None

    # Join wrapped gdb backtrace lines
    bt_lines = []
    cur = None
    in_bt = False
    for line in gdb_txt.splitlines():
        if re.match(r"^#\d+\s+", line):
            in_bt = True
            if cur is not None:
                bt_lines.append(cur)
            cur = line.strip()
        elif in_bt and cur is not None and (line.startswith(" ") or line.startswith("\t")):
            cur += " " + line.strip()
        elif in_bt:
            if cur is not None:
                bt_lines.append(cur)
                cur = None
            in_bt = False
    if cur is not None:
        bt_lines.append(cur)

    frames = []
    for fl in bt_lines[:15]:
        # Examples:
        # #0  0x0000007fb7a12340 in func_name (args...) from /path/lib.so
        # #1  0x0000007fb7a12340 [PAC] in func_name (args...) at file.c:123
        # #2  func_name (args...) at file.c:123
        m = re.match(r"^#(\d+)\s+(?:0x([0-9a-fA-F]+)\s+(?:\[PAC\]\s+)?in\s+)?(\S+)(.*)$", fl)
        if not m:
            continue
        idx, addr, func, rest = m.group(1), m.group(2), m.group(3), m.group(4)
        lib = None
        mf = re.search(r"\bfrom\s+(\S+)", rest)
        if mf:
            lib = os.path.basename(mf.group(1))
        if not lib and addr:
            lib = lib_for_addr(addr)
        ma = re.search(r"\bat\s+(\S+)", rest)
        if ma:
            src = os.path.basename(ma.group(1))
            lib = f"{lib} {src}" if lib else src
        if not lib:
            if addr and int(addr, 16) == 0:
                lib = "null-pc"
            else:
                lib = "executable"
        frames.append((idx, func, lib))

    if not frames:
        raw_txt = read_text("crash_raw.txt")
        for line in raw_txt.splitlines():
            m = re.match(r"^RAW #(\d+)\s+\S+\s+(\S+)\s+\+(\S+)\s+(.+)$", line)
            if m and len(frames) < 15:
                idx, path, off, sym = m.groups()
                lib = os.path.basename(path) if path != "?" else "unknown"
                frames.append((idx, sym.strip(), f"{lib}+{off}"))

    for idx, func, lib in frames[:15]:
        print(f"BT: #{idx} {func} ({lib})")
PY
