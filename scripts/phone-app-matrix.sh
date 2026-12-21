#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Purpose: launch every app the launcher shows (Debian + flatpak) the way phosh does, inside the RUNNING
#   session (its env), and report whether a window appears and the app stays up. Unlike phone-app-smoke.sh
#   it does not restart the session or invent an env. Apps already running are skipped (never killed).
# Usage: bash scripts/phone-app-matrix.sh   (env: MATRIX_ONLY=id,id  MATRIX_WAIT=seconds (default 25))
# Needs: phone with the LodOS desktop session running
# Output: APP <id> OK|NO_WINDOW|EXITED|SKIP <detail>; last line MATRIX_SUMMARY ok=N fail=N skip=N
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
source orch/env.sh >/dev/null 2>&1
source scripts/lib/app-guest.sh
PKG=org.lodos.app
mkdir -p build

cat > build/lodos-matrix.py <<'PY'
import os, re, shlex, signal, subprocess, sys, time
import gi
gi.require_version('Gio', '2.0')
from gi.repository import Gio
WAIT = float(os.environ.get('MATRIX_WAIT', '25'))
ONLY = [x for x in os.environ.get('MATRIX_ONLY', '').split(',') if x]
SKIP = {'sm.puri.OSK0'}  # phosh-owned
LOGD = os.path.expanduser('~/.cache/lodos-matrix'); os.makedirs(LOGD, exist_ok=True)
pat_tl = re.compile(r'xdg_surface[#@](\d+)\.get_toplevel\(')
pat_xs = re.compile(r'get_xdg_surface\(new id xdg_surface[#@](\d+),\s*wl_surface[#@](\d+)')
pat_attach = re.compile(r'wl_surface[#@](\d+)\.attach\(wl_buffer[#@]\d+')
noise = re.compile(r'^\[\s*\d+\.\d+\]|-> |wl_|xdg_|zwp_|zxdg_|wp_|^\s*$')

def x_windows():
    out = subprocess.run(['xwininfo', '-root', '-children'], capture_output=True, text=True,
                         env=dict(os.environ, DISPLAY=os.environ.get('DISPLAY', ':0'))).stdout
    return {l.split()[0] for l in out.splitlines() if re.match(r'\s+0x[0-9a-f]+ ', l) and re.search(r'\b(\d{3,})x(\d{3,})\+', l)}

def mapped(log):
    try: t = open(log, errors='replace').read()
    except OSError: return False
    xs = dict(pat_xs.findall(t))          # xdg_surface -> wl_surface
    tops = {xs.get(x) for x in pat_tl.findall(t)}
    return any(s in tops for s in pat_attach.findall(t))

def running(cmd0):
    return subprocess.run(['pgrep', '-f', cmd0], capture_output=True).returncode == 0

apps = sorted((a for a in Gio.AppInfo.get_all() if a.should_show()), key=lambda a: a.get_id() or '')
res = {'OK': 0, 'FAIL': 0, 'SKIP': 0}
for a in apps:
    aid = (a.get_id() or '').removesuffix('.desktop')
    if (ONLY and aid not in ONLY) or aid in SKIP:
        continue
    argv = [x for x in shlex.split(a.get_commandline() or '') if not re.fullmatch(r'%[a-zA-Z]', x) and x not in ('@@', '@@u')]
    if not argv:
        print(f'APP {aid} SKIP no Exec', flush=True); res['SKIP'] += 1; continue
    if a.get_boolean('Terminal'):
        print(f'APP {aid} SKIP terminal app', flush=True); res['SKIP'] += 1; continue
    flat = os.path.basename(argv[0]) == 'flatpak'
    key = aid if flat else argv[0]
    if running(key):
        print(f'APP {aid} SKIP already running (user app, left alone)', flush=True); res['SKIP'] += 1; continue
    log = os.path.join(LOGD, aid + '.log')
    base_x = x_windows()
    env = dict(os.environ, WAYLAND_DEBUG='client')
    t0 = time.time()
    p = subprocess.Popen(argv, stdin=subprocess.DEVNULL, stdout=open(log, 'w'), stderr=subprocess.STDOUT,
                         env=env, start_new_session=True)
    win, how = False, ''
    while time.time() - t0 < WAIT:
        time.sleep(1)
        if mapped(log): win, how = True, 'wayland'; break
        if x_windows() - base_x: win, how = True, 'x11'; break
        if p.poll() is not None and not flat: break
    took = time.time() - t0
    if win: time.sleep(5)  # stays up after mapping?
    alive = p.poll() is None
    lines = [l.strip() for l in open(log, errors='replace') if not noise.search(l)]
    err = next((l for l in reversed(lines) if re.search(r'error|fail|not found|denied|abort|assert|segmentation|cannot|unable', l, re.I)), lines[-1] if lines else '')
    if win and alive: st = 'OK'; detail = f'{how} {took:.0f}s'
    elif win: st = 'EXITED'; detail = f'window then exit rc={p.returncode} | {err[:160]}'
    elif not alive: st = 'EXITED'; detail = f'rc={p.returncode} no window | {err[:160]}'
    else: st = 'NO_WINDOW'; detail = f'alive {WAIT:.0f}s, no window | {err[:160]}'
    print(f'APP {aid} {st} {detail}', flush=True)
    res['OK' if st == 'OK' else 'FAIL'] += 1
    # stop only what this run started
    if flat: subprocess.run(['flatpak', 'kill', aid], capture_output=True)
    try: os.killpg(p.pid, signal.SIGTERM)
    except ProcessLookupError: pass
    time.sleep(2)
    try: os.killpg(p.pid, signal.SIGKILL)
    except ProcessLookupError: pass
print(f"MATRIX_SUMMARY ok={res['OK']} fail={res['FAIL']} skip={res['SKIP']}", flush=True)
PY
adb push -q build/lodos-matrix.py /data/local/tmp/lodos/lodos-matrix.py >/dev/null
adb shell "chmod 644 /data/local/tmp/lodos/lodos-matrix.py; run-as $PKG cp /data/local/tmp/lodos/lodos-matrix.py files/rootfs/home/lodos/.cache/lodos-matrix.py"
GT=3600 app_guest "E=\$(tr '\\0' '\\n' < /proc/\$(pgrep -x phosh)/environ | grep -v '^_=' | tr '\\n' ' ')
env \$E MATRIX_ONLY='${MATRIX_ONLY:-}' MATRIX_WAIT='${MATRIX_WAIT:-25}' python3 /home/lodos/.cache/lodos-matrix.py 2>&1
rm -f /home/lodos/.cache/lodos-matrix.py" | tr -d '\r' | grep -E '^(APP|MATRIX_SUMMARY) ' | tee build/phone-app-matrix.txt
adb shell rm -f /data/local/tmp/lodos/lodos-matrix.py; rm -f build/lodos-matrix.py
