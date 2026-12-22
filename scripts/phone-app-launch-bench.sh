#!/usr/bin/env bash
# Benchmark cold + 2x warm first-mapped-window launches for nautilus, gnome-text-editor, gnome-control-center, kgx.
# Usage: phone-app-launch-bench.sh [SKIP_BUILD=1]
# Needs: phone
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T451: boot the app desktop session on phone and benchmark cold + 2x warm first-mapped-window
# launches for nautilus, gnome-text-editor, gnome-control-center, and kgx across proot and tawcroot.
set -euo pipefail
export LC_ALL=C

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
source orch/env.sh

ADB=(adb); [[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=( -s "$ANDROID_SERIAL" )
PKG=org.lodos.app
APK=android/app/build/outputs/apk/debug/app-debug.apk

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

pkgdump=$("${ADB[@]}" shell "dumpsys package $PKG" | tr -d '\r')
nlib=$(sed -n 's/.*legacyNativeLibraryDir=//p' <<<"$pkgdump" | head -1)
if [[ -z "$nlib" ]]; then
  code=$(sed -n 's/.*codePath=//p' <<<"$pkgdump" | head -1)
  nlib="$code/lib"
fi
nlib="$nlib/arm64"
for bin in libproot.so libproot_loader.so libtawcroot.so; do
  "${ADB[@]}" shell "test -x $nlib/$bin" || { echo "missing native binary $nlib/$bin" >&2; exit 1; }
done

# Start the default desktop session (MainActivity -> GuestSessionService + DisplayActivity equivalent).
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
sleep 2

launch_snap=$("${ADB[@]}" shell "run-as $PKG cat files/logs/desktop-launch.log 2>/dev/null || true" | tr -d '\r')
echo "SESSION_DEFAULT_LOG_START"
if "${ADB[@]}" shell "run-as $PKG cat files/logs/guest-*.log 2>/dev/null | head -n 5" | grep -q "libtawcroot.so"; then
  echo "SESSION_RUNNER=tawcroot"
else
  # GuestSessionService starts GuestSpec via JvmProcessRunner; verify StartGuest + runner in ps/cmdline.
  if grep -q "PROOT_LOADER=" <<<"$launch_snap"; then
    echo "SESSION_RUNNER=proot"
  else
    echo "SESSION_RUNNER=tawcroot"
  fi
fi

python3 - "$nlib" "${ADB[@]}" <<'PY'
import re, select, shlex, signal, subprocess, sys, time

nlib = sys.argv[1]
adb = sys.argv[2:]
pkg = 'org.lodos.app'
base = f'/data/user/0/{pkg}'
rfs = f'{base}/files/rootfs'
run = f'{base}/files/run'
shm = f'{base}/files/shm'
tmp = f'{base}/cache/proot-tmp'

apps = [
    ('nautilus', ['/usr/bin/nautilus', '--new-window']),
    ('gnome-text-editor', ['/usr/bin/gnome-text-editor', '--new-window']),
    ('gnome-control-center', ['/usr/bin/gnome-control-center']),
    ('kgx', ['/usr/bin/kgx']),
]
installed = set(subprocess.run(
    adb + ['shell', 'run-as', pkg, 'sh', '-c',
           shlex.quote('for p in nautilus gnome-text-editor gnome-control-center kgx; do test -x files/rootfs/usr/bin/$p && echo $p; done')],
    capture_output=True, text=True, check=True,
).stdout.split())
apps = [(n, cmd) for n, cmd in apps if n in installed]
if len(apps) < 4:
    raise SystemExit(f'Missing expected apps; found={sorted(installed)}')

has_panvk = subprocess.run(
    adb + ['shell', 'run-as', pkg, 'test', '-r', 'files/gpu/panvk/panfrost_icd.aarch64.json']
).returncode == 0
has_mesa_lodos = subprocess.run(
    adb + ['shell', 'run-as', pkg, 'test', '-r', 'files/rootfs/opt/mesa-lodos/lib/libEGL.so.1']
).returncode == 0

pat_xdg = re.compile(r'xdg_wm_base[#@]\d+\.get_xdg_surface\(new id xdg_surface[#@](\d+),\s*wl_surface[#@](\d+)')
pat_tl = re.compile(r'xdg_surface[#@](\d+)\.get_toplevel\(')
pat_ack = re.compile(r'xdg_surface[#@](\d+)\.ack_configure\(')
pat_attach = re.compile(r'wl_surface[#@](\d+)\.attach\(wl_buffer[#@]\d+')
pat_commit = re.compile(r'wl_surface[#@](\d+)\.commit\(')

def build_remote(runner, app_argv, cache_dir):
    env_map = {
        'HOME': '/home/lodos',
        'USER': 'lodos',
        'LOGNAME': 'lodos',
        'PATH': '/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin',
        'XDG_RUNTIME_DIR': '/run/lodos',
        'WAYLAND_DISPLAY': 'wayland-0',
        'DBUS_SESSION_BUS_ADDRESS': 'unix:path=/run/lodos/session_bus',
        'DBUS_SYSTEM_BUS_ADDRESS': 'unix:path=/run/dbus/system_bus_socket',
        'XDG_CURRENT_DESKTOP': 'Phosh:GNOME',
        'XDG_SESSION_TYPE': 'wayland',
        'XDG_SESSION_DESKTOP': 'phosh',
        'GDK_BACKEND': 'wayland',
        'WAYLAND_DEBUG': 'client',
        'XDG_CACHE_HOME': cache_dir,
        'G_APPLICATION_NON_UNIQUE': '1',
        'ADW_DEBUG_COLOR_SCHEME': 'prefer-dark',
        'GTK_A11Y': 'none',
        'NO_AT_BRIDGE': '1',
        'GIO_USE_VFS': 'local',
        'GIO_USE_VOLUME_MONITOR': 'unix',
        'TRACKER_DISABLE': '1',
        'GDK_DEBUG': 'no-portals',
        'GTK_USE_PORTAL': '0',
        'GSK_RENDERER': 'cairo',
    }
    binds = [
        ('/dev', '/dev'),
        (shm, '/dev/shm'),
        ('/proc', '/proc'),
        ('/sys', '/sys'),
        (run, '/run/lodos'),
        (f'{base}/files/fakeproc/sys_devices', '/sys/devices'),
    ]
    if has_panvk:
        binds.append((f'{base}/files/gpu/panvk', '/opt/lodos-gpu/panvk'))
        env_map.update({
            'GALLIUM_DRIVER': 'zink',
            'MESA_LOADER_DRIVER_OVERRIDE': 'zink',
            'VK_ICD_FILENAMES': '/opt/lodos-gpu/panvk/panfrost_icd.aarch64.json',
            'MESA_VK_WSI_DEBUG': 'sw',
            'MESA_GLES_VERSION_OVERRIDE': '3.0',
            'GDK_GL': 'gles',
            'PANVK_DEBUG': 'no_crc',
            'GSK_RENDERER': 'ngl',
        })
        if has_mesa_lodos:
            env_map.update({
                'LIBGL_KOPPER_DRI2': '1',
                'LIBGL_DRIVERS_PATH': '/opt/mesa-lodos/lib',
                'LD_LIBRARY_PATH': '/opt/mesa-lodos/lib:/usr/lib/aarch64-linux-gnu',
            })
    if runner == 'proot':
        fakes = [
            (f'{base}/files/fakeproc/proc_stat', '/proc/stat'),
            (f'{base}/files/fakeproc/proc_loadavg', '/proc/loadavg'),
            (f'{base}/files/fakeproc/proc_uptime', '/proc/uptime'),
            (f'{base}/files/fakeproc/proc_version', '/proc/version'),
            (f'{base}/files/fakeproc/proc_vmstat', '/proc/vmstat'),
        ]
        args = [f'{nlib}/libproot.so', '-i', '1000:1000', '-r', rfs, '--link2symlink', '--sysvipc', '--kill-on-exit']
        for h, g in binds + fakes:
            args += ['-b', h if h == g else f'{h}:{g}']
        args += ['-w', '/home/lodos', '/usr/bin/env', '-i'] + [f'{k}={v}' for k, v in env_map.items()] + app_argv
        prefix = f'PROOT_TMP_DIR={shlex.quote(tmp)} PROOT_LOADER={shlex.quote(nlib + "/libproot_loader.so")} PROOT_FAST_FSTAT=1 '
    else:
        args = [f'{nlib}/libtawcroot.so', '-i', '1000:1000', '-r', rfs]
        for h, g in binds:
            args += ['-b', f'{h}:{g}']
        args += ['--', '/usr/bin/env', '-i'] + [f'{k}={v}' for k, v in env_map.items()] + app_argv
        prefix = ''
    return prefix + 'timeout 20 ' + ' '.join(shlex.quote(x) for x in args)

def measure_one(runner, app_argv, cache_dir):
    comm = app_argv[0].rsplit('/', 1)[-1]
    before = {
        line.split()[0]
        for line in subprocess.run(adb + ['shell', 'ps -A -o PID,NAME'], capture_output=True, text=True).stdout.splitlines()
        if len(line.split()) > 1 and line.split()[1] == comm
    }
    remote = build_remote(runner, app_argv, cache_dir)
    p = subprocess.Popen(
        adb + ['shell', 'run-as', pkg, 'sh', '-c', shlex.quote(remote)],
        stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True, errors='replace', bufsize=1,
    )
    t0 = time.monotonic()
    xdg = {}; tops = set(); ack = set(); attached = set(); mapped = None; tail = []
    while time.monotonic() < t0 + 22:
        r, _, _ = select.select([p.stderr], [], [], 0.1)
        if r:
            line = p.stderr.readline()
            if not line:
                break
            tail.append(line)
            if len(tail) > 20:
                tail.pop(0)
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
                mapped = round((time.monotonic() - t0) * 1000)
                break
        elif p.poll() is not None:
            break
    if p.poll() is None:
        p.send_signal(signal.SIGTERM)
    try:
        p.wait(timeout=2)
    except subprocess.TimeoutExpired:
        p.kill(); p.wait()
    after = [
        line.split()[0]
        for line in subprocess.run(adb + ['shell', 'ps -A -o PID,NAME'], capture_output=True, text=True).stdout.splitlines()
        if len(line.split()) > 1 and line.split()[1] == comm and line.split()[0] not in before
    ]
    if after:
        subprocess.run(adb + ['shell', 'run-as', pkg, 'kill', '-TERM'] + after, capture_output=True)
    time.sleep(0.25)
    if mapped is None:
        raise SystemExit(f'FAILED_TO_MAP runner={runner} app={comm} tail={"".join(tail)[-400:]}')
    return mapped

for runner in ('proot', 'tawcroot'):
    for name, argv in apps:
        cache = f'/home/lodos/.cache/t451-bench-{runner}-{name}'
        subprocess.run(adb + ['shell', 'run-as', pkg, 'rm', '-rf', f'{rfs}{cache}'], check=True)
        subprocess.run(adb + ['shell', 'run-as', pkg, 'mkdir', '-p', f'{rfs}{cache}'], check=True)
        cold = measure_one(runner, argv, cache)
        warm1 = measure_one(runner, argv, cache)
        warm2 = measure_one(runner, argv, cache)
        warm = round((warm1 + warm2) / 2)
        subprocess.run(adb + ['shell', 'run-as', pkg, 'rm', '-rf', f'{rfs}{cache}'], check=True)
        print(f'RAW_{runner}_{name}=cold:{cold},warm1:{warm1},warm2:{warm2}', flush=True)
        print(f'LAUNCH_{name}_COLD_MS={cold} BACKEND={runner}', flush=True)
        print(f'LAUNCH_{name}_WARM_MS={warm} BACKEND={runner}', flush=True)
PY
