#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Purpose: smoke-test the desktop session rootless sudo bridge (apt-get install + Ctrl-C + hostname=lodos).
# Usage: bash scripts/phone-sudo-test.sh   (env: ANDROID_SERIAL)
# Needs: phone, net
# T459: Desktop session rootless sudo bridge (apt-get install + Ctrl-C + hostname=lodos).
set -euo pipefail
export LC_ALL=C
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
source orch/env.sh

PKG=org.lodos.app
APK=android/app/build/outputs/apk/debug/app-debug.apk
ADB=(adb); [[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=( -s "$ANDROID_SERIAL" )

cleanup() {
  set +e
  "${ADB[@]}" shell am force-stop "$PKG" >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

# 1. Unit tests + debug APK build/install.
python3 -m unittest discover -s tests/sudo -q
./android/gradlew -p android --no-daemon --console=plain -q \
  :app:testDebugUnitTest --tests '*RootExec*' --tests '*GuestUserSetup*' --tests '*GuestLaunch*' \
  :app:assembleDebug </dev/null
"${ADB[@]}" install -r "$APK" >/dev/null

"${ADB[@]}" shell "run-as $PKG test -x files/rootfs/bin/bash" || { echo "guest rootfs missing" >&2; exit 1; }

top_activity() {
  "${ADB[@]}" shell "dumpsys activity activities 2>/dev/null | grep -E 'topResumedActivity=|mResumedActivity:' | head -1" | tr -d '\r'
}

dump=$("${ADB[@]}" shell "dumpsys package $PKG" | tr -d '\r')
nlib=$(sed -n 's/.*legacyNativeLibraryDir=//p' <<<"$dump" | head -1)
if [[ -z "$nlib" ]]; then code=$(sed -n 's/.*codePath=//p' <<<"$dump" | head -1); nlib="$code/lib"; fi
nlib="$nlib/arm64"
base=/data/user/0/$PKG
rfs=$base/files/rootfs
shm=$base/files/shm
run=$base/files/run
tawcroot="$nlib/libtawcroot.so"

run_as_lodos_in_session() {
  local b64
  b64=$(printf '%s' "$1" | base64 -w0)
  "${ADB[@]}" shell "run-as $PKG sh -c \"exec $tawcroot -i 1000:1000 -r $rfs -b /dev:/dev -b $shm:/dev/shm -b /proc:/proc -b /sys:/sys -b $run:/run/lodos -- /usr/bin/env -i HOME=/home/lodos USER=lodos LOGNAME=lodos HOSTNAME=lodos PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin TERM=xterm-256color LANG=C.UTF-8 XDG_RUNTIME_DIR=/run/lodos WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/lodos/session_bus /bin/bash -c 'echo $b64 | base64 -d | /bin/bash'\""
}

# 2. Boot desktop session and wait for phosh + root-exec.sock.
"${ADB[@]}" shell am force-stop "$PKG" >/dev/null 2>&1 || true
bash "$(git rev-parse --show-toplevel)/scripts/logcat-rotate.sh" "${ADB[@]}"
"${ADB[@]}" shell am start -W -a android.intent.action.MAIN -c android.intent.category.LAUNCHER -n "$PKG/.MainActivity" >/dev/null

desk_ok=0
deadline=$(( $(date +%s) + 90 ))
while (( $(date +%s) <= deadline )); do
  TOP=$(top_activity)
  if grep -q 'BlackActivity' <<<"$TOP"; then
    "${ADB[@]}" shell am start -n "$PKG/.DisplayActivity" --es client session >/dev/null 2>&1 || true
    sleep 1
    continue
  fi
  if [[ "$TOP" == *"$PKG/.DisplayActivity"* ]] && \
     "${ADB[@]}" shell 'ps -A -o NAME' | tr -d '\r' | grep -qE '(^|/)phosh([[:space:]]|$)' && \
     "${ADB[@]}" shell "run-as $PKG test -S files/run/root-exec.sock" >/dev/null 2>&1; then
    desk_ok=1
    break
  fi
  sleep 2
done
[[ "$desk_ok" -eq 1 ]] || {
  "${ADB[@]}" shell "run-as $PKG tail -40 files/rootfs/tmp/lodos-desk/init.log" >&2 || true
  echo "Desktop session / root-exec.sock not ready within 90s (top=$TOP)" >&2
  exit 1
}

# 3. Verify shim installation, sudo id -u, pkexec id -u, interactive PTY + Ctrl-C, apt-get install cowsay, hostname.
GUEST_OUT=$(run_as_lodos_in_session '
set -euo pipefail
test ! -e /usr/bin/sudo
test "$(command -v sudo)" = "/usr/local/bin/sudo"
test "$(command -v pkexec)" = "/usr/local/bin/pkexec"

sudo_uid=$(sudo id -u | tr -d "\r")
pkexec_uid=$(pkexec id -u | tr -d "\r")
test "$sudo_uid" = "0"
test "$pkexec_uid" = "0"
echo "SUDO_ID=$sudo_uid"

# Interactive PTY + Ctrl-C signal forwarding check.
python3 - <<PY
import os, pty, select, time

def run_pty(cmd, send_ctrl_c=False):
    pid, fd = pty.fork()
    if pid == 0:
        os.execvp(cmd[0], cmd)
    out = bytearray()
    sent_sig = False
    t0 = time.monotonic()
    fd_open = True
    while True:
        if fd_open:
            r, _, _ = select.select([fd], [], [], 0.1)
            if r:
                try:
                    chunk = os.read(fd, 4096)
                except OSError:
                    chunk = b""
                if not chunk:
                    fd_open = False
                else:
                    out.extend(chunk)
        else:
            time.sleep(0.05)
        if send_ctrl_c and not sent_sig and time.monotonic() - t0 > 0.6:
            os.write(fd, b"\x03")
            sent_sig = True
        wpid, status = os.waitpid(pid, os.WNOHANG)
        if wpid == pid:
            while fd_open:
                r2, _, _ = select.select([fd], [], [], 0.05)
                if not r2:
                    break
                try:
                    c = os.read(fd, 4096)
                except OSError:
                    break
                if not c:
                    break
                out.extend(c)
            os.close(fd)
            code = os.waitstatus_to_exitcode(status)
            return code, out.decode("utf-8", errors="replace"), time.monotonic() - t0
        if time.monotonic() - t0 > 10:
            os.kill(pid, 9)
            os.waitpid(pid, 0)
            os.close(fd)
            raise TimeoutError(f"PTY cmd timed out: {cmd}")

c1, o1, _ = run_pty(["sudo", "id", "-u"])
assert c1 == 0 and o1.strip() == "0", f"pty sudo id failed: {c1} {o1!r}"

c2, _, dt = run_pty(["sudo", "sleep", "30"], send_ctrl_c=True)
assert c2 == 130 and dt < 5.0, f"pty ctrl-c failed: code={c2} dt={dt:.2f}s"
PY

sudo apt-get purge -y cowsay >/dev/null 2>&1 || true
if ! sudo DEBIAN_FRONTEND=noninteractive apt-get install -y cowsay >/tmp/t459-apt.log 2>&1; then
  sudo apt-get update -q >>/tmp/t459-apt.log 2>&1
  sudo DEBIAN_FRONTEND=noninteractive apt-get install -y cowsay >>/tmp/t459-apt.log 2>&1
fi
cowsay_out=$(/usr/games/cowsay ok)
grep -q "< ok >" <<<"$cowsay_out"
echo "APT_OK=1"

h_cmd=$(hostname | tr -d "\r")
u_cmd=$(uname -n | tr -d "\r")
test "$h_cmd" = "lodos"
test "$u_cmd" = "lodos"
echo "HOSTNAME=$h_cmd"
' | tr -d '\r')

printf '%s\n' "$GUEST_OUT"
grep -q '^SUDO_ID=0$' <<<"$GUEST_OUT"
grep -q '^APT_OK=1$' <<<"$GUEST_OUT"
grep -q '^HOSTNAME=lodos$' <<<"$GUEST_OUT"
