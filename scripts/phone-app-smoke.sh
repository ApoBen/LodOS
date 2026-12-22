#!/usr/bin/env bash
# Launch every visible .desktop app one by one and check that it maps a toplevel and stays alive.
# Usage: phone-app-smoke.sh [SKIP_BUILD=1 RUNNER=proot|tawcroot SMOKE_ONLY=id,id SMOKE_WAIT=seconds]
# Needs: phone
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T454: start the app desktop session on phone, then launch every visible
# .desktop app (NoDisplay!=true) one by one under the session env and check that
# it maps a toplevel (xdg Wayland or X11 via XWayland) and stays alive for SMOKE_WAIT s. Prints APP_OK/APP_FAIL/OK_<id>/FAIL_<id>.
# Env: SKIP_BUILD=1 skips gradle+install; RUNNER=proot|tawcroot (default proot, as in code);
# SMOKE_ONLY=id,id tests a subset; SMOKE_WAIT=seconds (default 20) before the alive/mapped check.
set -euo pipefail
export LC_ALL=C

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
source orch/env.sh

ADB=(adb); [[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=( -s "$ANDROID_SERIAL" )
PKG=org.lodos.app
APK=android/app/build/outputs/apk/debug/app-debug.apk
OUT=build/phone-app-smoke
mkdir -p "$OUT"
RUNNER="${RUNNER:-proot}"

cleanup() {
  set +e
  "${ADB[@]}" shell am force-stop "$PKG" >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

if [[ "${SKIP_BUILD:-0}" != 1 ]]; then
  ./android/gradlew -p android --no-daemon --console=plain -q :app:assembleDebug </dev/null
  "${ADB[@]}" install -r "$APK" </dev/null >/dev/null
fi

"${ADB[@]}" shell "run-as $PKG test -x files/rootfs/usr/bin/phoc" || {
  echo "PHONE_GUEST_MISSING=1; run scripts/phone-app-desktop-test.sh first" >&2
  exit 1
}

# Same desktop bring-up as scripts/phone-app-launch-bench.sh.
"${ADB[@]}" shell am force-stop "$PKG" >/dev/null 2>&1 || true
bash "$(git rev-parse --show-toplevel)/scripts/logcat-rotate.sh" "${ADB[@]}"
"${ADB[@]}" shell am start-foreground-service -n "$PKG/.session.GuestSessionService" \
  -a org.lodos.app.session.START --ez sdcard_granted false --ez debug_external_display true >/dev/null
sleep 1
"${ADB[@]}" shell am start -W -n "$PKG/.DisplayActivity" --es client session >/dev/null
ready=0
for _ in $(seq 1 90); do
  psout=$("${ADB[@]}" shell 'ps -A -o NAME' | tr -d '\r')
  if grep -qE '(^|/)phosh$' <<<"$psout" && grep -qE '(^|/)phoc$' <<<"$psout" && \
     "${ADB[@]}" shell "run-as $PKG test -S files/run/wayland-0 && run-as $PKG test -S files/run/session_bus"; then
    ready=1
    break
  fi
  if "${ADB[@]}" logcat -d -s LodOS.Session | grep -q 'state=Failed'; then
    "${ADB[@]}" logcat -d -s LodOS.Session >&2
    exit 1
  fi
  sleep 1
done
[[ "$ready" = 1 ]] || { echo "PHONE_DESKTOP_NOT_READY=1" >&2; exit 1; }
sleep 3

pkgdump=$("${ADB[@]}" shell "dumpsys package $PKG" | tr -d '\r')
nlib=$(sed -n 's/.*legacyNativeLibraryDir=//p' <<<"$pkgdump" | head -1)
if [[ -z "$nlib" ]]; then
  code=$(sed -n 's/.*codePath=//p' <<<"$pkgdump" | head -1)
  nlib="$code/lib"
fi
nlib="$nlib/arm64"

python3 - "$nlib" "$RUNNER" "$OUT" "${ADB[@]}" <<'PY'
import os, re, select, shlex, signal, subprocess, sys, time

nlib, runner, out = sys.argv[1], sys.argv[2], sys.argv[3]
adb = sys.argv[4:]
pkg = 'org.lodos.app'
base = f'/data/user/0/{pkg}'
rfs = f'{base}/files/rootfs'
run = f'{base}/files/run'
shm = f'{base}/files/shm'
tmp = f'{base}/cache/proot-tmp'
WAIT_S = float(os.environ.get('SMOKE_WAIT', '20'))
xdisplay = ''

def guest(sh):
    return subprocess.run(adb + ['shell', 'run-as', pkg, 'sh', '-c', shlex.quote(sh)],
                          capture_output=True, text=True, errors='replace').stdout.replace('\r', '')

# Visible apps: NoDisplay!=true, Exec present. Skip non-app entries.
SKIP = {'foot-server', 'footclient', 'foot', 'org.gnome.Calculator', 'org.gnome.clocks', 'org.gnome.Epiphany', 'sm.puri.OSK0'}  # T456 removes foot/Calculator/Clocks/Web; OSK is phosh-owned
apps = []
for line in guest('cd files/rootfs/usr/share/applications && for f in *.desktop; do '
                  'grep -q "^NoDisplay=true" "$f" && continue; '
                  'e=$(grep -m1 "^Exec=" "$f" | cut -d= -f2-); [ -n "$e" ] && echo "${f%.desktop}|$e"; done; true').splitlines():
    if '|' not in line:
        continue
    app_id, ex = line.split('|', 1)
    if app_id in SKIP:
        print(f'SKIP_{app_id}=non-app', flush=True)
        continue
    argv = [a for a in shlex.split(ex) if not re.fullmatch(r'%[a-zA-Z]', a)]
    apps.append((app_id, argv))
if not apps:
    raise SystemExit('no visible apps found')

has_panvk = subprocess.run(adb + ['shell', 'run-as', pkg, 'test', '-r', 'files/gpu/panvk/panfrost_icd.aarch64.json']).returncode == 0
has_mesa_lodos = subprocess.run(adb + ['shell', 'run-as', pkg, 'test', '-r', 'files/rootfs/opt/mesa-lodos/lib/libEGL.so.1']).returncode == 0

pat_xdg = re.compile(r'xdg_wm_base[#@]\d+\.get_xdg_surface\(new id xdg_surface[#@](\d+),\s*wl_surface[#@](\d+)')
pat_tl = re.compile(r'xdg_surface[#@](\d+)\.get_toplevel\(')
pat_ack = re.compile(r'xdg_surface[#@](\d+)\.ack_configure\(')
pat_attach = re.compile(r'wl_surface[#@](\d+)\.attach\(wl_buffer[#@]\d+')
pat_commit = re.compile(r'wl_surface[#@](\d+)\.commit\(')
pat_err = re.compile(r'(SIG[A-Z]+|Segmentation|fault|Aborted|CRITICAL|ERROR|ERR|assert|panic|Failed|failed|not found|No such)', re.I)

def find_xdisplay():
    for name in guest('ls files/rootfs/tmp/.X11-unix 2>/dev/null').split():
        if re.fullmatch(r'X\d+', name):
            return ':' + name[1:]
    return ''

def build_remote(app_argv, cache_dir):
    env_map = {
        'HOME': '/home/lodos', 'USER': 'lodos', 'LOGNAME': 'lodos',
        'PATH': '/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin',
        'XDG_RUNTIME_DIR': '/run/lodos', 'WAYLAND_DISPLAY': 'wayland-0',
        'DBUS_SESSION_BUS_ADDRESS': 'unix:path=/run/lodos/session_bus',
        'DBUS_SYSTEM_BUS_ADDRESS': 'unix:path=/run/dbus/system_bus_socket',
        'XDG_CURRENT_DESKTOP': 'Phosh:GNOME', 'XDG_SESSION_TYPE': 'wayland',
        'XDG_SESSION_DESKTOP': 'phosh', 'GDK_BACKEND': 'wayland', 'WAYLAND_DEBUG': 'client',
        'XDG_CACHE_HOME': cache_dir, 'G_APPLICATION_NON_UNIQUE': '1',
        'GTK_A11Y': 'none', 'NO_AT_BRIDGE': '1', 'GIO_USE_VFS': 'local',
        'GIO_USE_VOLUME_MONITOR': 'unix', 'TRACKER_DISABLE': '1',
        'QT_XCB_GL_INTEGRATION': 'none',  # Qt5 xcb EGL cannot find a visual on XWayland+panvk; Krita then runs without GL
        'GDK_DEBUG': 'no-portals', 'GTK_USE_PORTAL': '0', 'GSK_RENDERER': 'cairo',
    }
    binds = [('/dev', '/dev'), (shm, '/dev/shm'), ('/proc', '/proc'), ('/sys', '/sys'),
             (run, '/run/lodos'), (f'{base}/files/fakeproc/sys_devices', '/sys/devices')]
    if has_panvk:
        binds.append((f'{base}/files/gpu/panvk', '/opt/lodos-gpu/panvk'))
        env_map.update({
            'GALLIUM_DRIVER': 'zink', 'MESA_LOADER_DRIVER_OVERRIDE': 'zink',
            'VK_ICD_FILENAMES': '/opt/lodos-gpu/panvk/panfrost_icd.aarch64.json',
            'MESA_VK_WSI_DEBUG': 'sw', 'MESA_GLES_VERSION_OVERRIDE': '3.0',
            'GDK_GL': 'gles', 'PANVK_DEBUG': 'no_crc', 'GSK_RENDERER': 'ngl',
        })
        if has_mesa_lodos:
            env_map.update({'LIBGL_KOPPER_DRI2': '1', 'LIBGL_DRIVERS_PATH': '/opt/mesa-lodos/lib',
                            'LD_LIBRARY_PATH': '/opt/mesa-lodos/lib:/usr/lib/aarch64-linux-gnu'})
    if xdisplay:  # Krita (Qt5) refuses QT_QPA_PLATFORM=wayland and needs XWayland, like a real session
        env_map['DISPLAY'] = xdisplay
    env_map.update(kv.split('=', 1) for kv in os.environ.get('SMOKE_EXTRA_ENV', '').split() if '=' in kv)  # debug knob
    envs = [f'{k}={v}' for k, v in env_map.items()]
    if runner == 'proot':
        fakes = [(f'{base}/files/fakeproc/{n}', f'/proc/{g}') for n, g in
                 [('proc_stat', 'stat'), ('proc_loadavg', 'loadavg'), ('proc_uptime', 'uptime'),
                  ('proc_version', 'version'), ('proc_vmstat', 'vmstat')]]
        args = [f'{nlib}/libproot.so', '-i', '1000:1000', '-r', rfs, '--link2symlink', '--sysvipc', '--kill-on-exit']
        for h, g in binds + fakes:
            args += ['-b', h if h == g else f'{h}:{g}']
        args += ['-w', '/home/lodos', '/usr/bin/env', '-i'] + envs + app_argv
        prefix = f'PROOT_TMP_DIR={shlex.quote(tmp)} PROOT_LOADER={shlex.quote(nlib + "/libproot_loader.so")} PROOT_FAST_FSTAT=1 '
    else:
        args = [f'{nlib}/libtawcroot.so', '-i', '1000:1000', '-r', rfs]
        for h, g in binds:
            args += ['-b', f'{h}:{g}']
        args += ['--', '/usr/bin/env', '-i'] + envs + app_argv
        prefix = ''
    return prefix + 'timeout 30 ' + ' '.join(shlex.quote(x) for x in args)

def x_windows(cache):
    # X11 windows (XWayland clients such as Krita never send xdg_toplevel over WAYLAND_DEBUG)
    if not xdisplay:
        return set()
    out = subprocess.run(adb + ['shell', 'run-as', pkg, 'sh', '-c',
                                shlex.quote(build_remote(['xwininfo', '-root', '-children'], cache))],
                         capture_output=True, text=True, errors='replace').stdout
    return set(re.findall(r'^\s*(0x[0-9a-f]+) ', out.replace('\r', ''), re.M))

def check(app_id, app_argv):
    cache = f'/home/lodos/.cache/t454-smoke-{app_id}'
    guest(f'rm -rf {rfs}{cache}; mkdir -p {rfs}{cache}')
    xbefore = x_windows(cache)
    p = subprocess.Popen(adb + ['shell', 'run-as', pkg, 'sh', '-c', shlex.quote(build_remote(app_argv, cache))],
                         stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True, errors='replace', bufsize=1)
    t0 = time.monotonic()
    xdg, tops, ack, attached, mapped = {}, set(), set(), set(), False
    log = []
    rc = None
    while time.monotonic() - t0 < WAIT_S:
        r, _, _ = select.select([p.stderr], [], [], 0.1)
        if r:
            line = p.stderr.readline()
            if not line:
                break
            log.append(line)
            m = pat_xdg.search(line)
            if m: xdg[m.group(1)] = m.group(2)
            m = pat_tl.search(line)
            if m: tops.add(m.group(1))
            m = pat_ack.search(line)
            if m and m.group(1) in tops and m.group(1) in xdg: ack.add(xdg[m.group(1)])
            m = pat_attach.search(line)
            if m: attached.add(m.group(1))
            m = pat_commit.search(line)
            if m and m.group(1) in ack and m.group(1) in attached:
                mapped = True
        elif p.poll() is not None:
            break
    alive = p.poll() is None
    if alive and not mapped and xdisplay and x_windows(cache) - xbefore:
        mapped = True
    if alive:
        p.send_signal(signal.SIGTERM)
    try:
        p.wait(timeout=3)
    except subprocess.TimeoutExpired:
        p.kill(); p.wait()
    rc = p.returncode
    # Kill every process of this app (proot wrapper, helpers) by its unique XDG_CACHE_HOME, so the next app starts alone.
    guest(f'for p in /proc/[0-9]*; do tr "\\0" "\\n" <"$p/environ" 2>/dev/null | grep -qx "XDG_CACHE_HOME={cache}" && kill -KILL "${{p#/proc/}}"; done; true')
    time.sleep(0.3)
    text = ''.join(log)
    open(f'{out}/{app_id}.log', 'w').write(text)
    if mapped and alive:
        return None
    hits = [l.strip() for l in log if pat_err.search(l) and 'WAYLAND_DEBUG' not in l][-3:]
    if not mapped:
        why = 'no_toplevel_commit' if alive else f'exited_rc={rc}_before_map'
    else:
        why = f'exited_rc={rc}_after_map'
    if hits:
        why += ':' + ' | '.join(hits)
    if not hits and log:
        why += ':' + log[-1].strip()
    return re.sub(r'\s+', '_', why)[:300]

xdisplay = find_xdisplay()
print(f'XDISPLAY={xdisplay or "none"}', flush=True)
ok = fail = 0
only = set(filter(None, os.environ.get('SMOKE_ONLY', '').split(',')))
for app_id, argv in apps:
    if only and app_id not in only:
        continue
    why = check(app_id, argv)
    if why is None:
        ok += 1
        print(f'OK_{app_id}', flush=True)
    else:
        fail += 1
        print(f'FAIL_{app_id}={why}', flush=True)
print(f'APP_OK={ok}', flush=True)
print(f'APP_FAIL={fail}', flush=True)
PY
