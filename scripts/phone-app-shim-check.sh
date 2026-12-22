#!/usr/bin/env bash
# Verify systemd1 D-Bus shim activation inside real app-started phone desktop session.
# Usage: phone-app-shim-check.sh [SKIP_BUILD=1]
# Needs: phone
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T318: verify systemd1 D-Bus shim activation inside the real app-started phone
# desktop session (T312 wiring). Never uninstalls or clears org.lodos.app.
set -euo pipefail
export LC_ALL=C

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
[ -f orch/env.sh ] && source orch/env.sh

ADB=(adb)
[[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=( -s "$ANDROID_SERIAL" )
PKG=org.lodos.app
APK=android/app/build/outputs/apk/debug/app-debug.apk

[ -x build/systemd-user-shim-aarch64 ] || {
  echo "missing build/systemd-user-shim-aarch64 (run scripts/build-systemd-shim.sh)" >&2
  exit 1
}

if [[ "${SKIP_BUILD:-0}" != "1" ]]; then
  build_log=$(mktemp "${TMPDIR:-/tmp}/lodos-t318-build.XXXXXX")
  if ! (cd android && ./gradlew --no-daemon --console=plain -q :app:assembleDebug) >"$build_log" 2>&1 </dev/null; then
    tail -40 "$build_log" >&2
    rm -f "$build_log"
    exit 1
  fi
  rm -f "$build_log"
fi
[ -f "$APK" ] || { echo "missing debug APK: $APK" >&2; exit 1; }
unzip -l "$APK" | grep -q 'assets/systemd-user-shim$' || {
  echo "assets/systemd-user-shim missing from $APK" >&2
  exit 1
}

# In-place debug update only (R79: never uninstall, never pm clear).
"${ADB[@]}" install -r "$APK" >/dev/null

# Verify the private rootfs and phosh are present before launching.
"${ADB[@]}" shell "run-as $PKG test -x files/rootfs/usr/libexec/phosh" || {
  echo "guest phosh missing in $PKG private rootfs (run scripts/phone-app-desktop-test.sh first)" >&2
  exit 1
}

# Start a fresh desktop session through the normal launcher intent.
"${ADB[@]}" shell am force-stop "$PKG" || true
sleep 1
bash "$(git rev-parse --show-toplevel)/scripts/logcat-rotate.sh" "${ADB[@]}"
"${ADB[@]}" shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null

ready=0
for _ in $(seq 1 90); do
  ps_out=$("${ADB[@]}" shell 'ps -A -o USER,NAME' | tr -d '\r')
  if grep -Eq '^u0_a[0-9]+[[:space:]]+phoc([[:space:]]|$)' <<<"$ps_out" &&
     grep -Eq '^u0_a[0-9]+[[:space:]]+phosh([[:space:]]|$)' <<<"$ps_out"; then
    ready=1
    break
  fi
  if "${ADB[@]}" logcat -d -s LodOS.Session | grep -q 'state=Failed'; then
    "${ADB[@]}" logcat -d -s LodOS.Session >&2
    exit 1
  fi
  sleep 1
done
[[ "$ready" = 1 ]] || {
  "${ADB[@]}" logcat -d -s LodOS.Session >&2
  echo "timed out waiting for phoc and phosh" >&2
  exit 1
}

sock_ready=0
for _ in $(seq 1 30); do
  if "${ADB[@]}" shell "run-as $PKG test -S files/run/session_bus" 2>/dev/null; then
    sock_ready=1
    break
  fi
  sleep 0.5
done
[[ "$sock_ready" = 1 ]] || {
  echo "timed out waiting for files/run/session_bus" >&2
  "${ADB[@]}" shell "run-as $PKG tail -30 files/rootfs/tmp/lodos-desk/init.log 2>/dev/null" | tr -d '\r' >&2 || true
  exit 1
}

pkg_dump=$("${ADB[@]}" shell "dumpsys package $PKG" | tr -d '\r')
nlib_base=$(grep -m1 'legacyNativeLibraryDir=' <<<"$pkg_dump" | sed 's/.*legacyNativeLibraryDir=//')
if [[ -z "$nlib_base" ]]; then
  code_path=$(grep -m1 'codePath=' <<<"$pkg_dump" | sed 's/.*codePath=//')
  nlib_base="${code_path}/lib"
fi
NLIB="${nlib_base}/arm64"
"${ADB[@]}" shell "run-as $PKG test -x '$NLIB/libproot.so'" || {
  echo "libproot.so not executable at $NLIB" >&2
  exit 1
}

# Enter the running guest as the app uid via proot, inspect /proc/<pid>/environ of
# the live phosh (or phoc) session client, and activate org.freedesktop.systemd1
# Manager.ListUnits on that exact bus address.
probe_out=$("${ADB[@]}" shell "run-as $PKG sh -c '
set -eu
BASE=\$(pwd)
export PROOT_LOADER=\"$NLIB/libproot_loader.so\"
export PROOT_TMP_DIR=\"\$BASE/cache/proot-tmp\"
mkdir -p \"\$PROOT_TMP_DIR\"
exec \"$NLIB/libproot.so\" -0 -r \"\$BASE/files/rootfs\" --link2symlink --sysvipc --kill-on-exit \
  -b /dev -b \"\$BASE/files/shm:/dev/shm\" -b /proc -b /sys -b \"\$BASE/files/run:/run/lodos\" \
  -w /root /usr/bin/env -i HOME=/root PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
  XDG_RUNTIME_DIR=/run/lodos \
  /bin/sh -c \"
    set -eu
    client_pid=\\\"\\\"
    client_comm=\\\"\\\"
    bus_env=\\\"\\\"
    for target in phosh phoc; do
      for p in /proc/[0-9]*; do
        [ -r \\\"\\\$p/comm\\\" ] && [ -r \\\"\\\$p/environ\\\" ] || continue
        c=\\\$(cat \\\"\\\$p/comm\\\" 2>/dev/null || true)
        [ \\\"\\\$c\\\" = \\\"\\\$target\\\" ] || continue
        v=\\\$(tr \\\"\\\\0\\\" \\\"\\\\n\\\" < \\\"\\\$p/environ\\\" 2>/dev/null | sed -n \\\"s/^DBUS_SESSION_BUS_ADDRESS=//p\\\" | head -n 1 || true)
        if [ -n \\\"\\\$v\\\" ]; then
          client_pid=\\\${p#/proc/}
          client_comm=\\\"\\\$c\\\"
          bus_env=\\\"\\\$v\\\"
          break
        fi
      done
      [ -n \\\"\\\$bus_env\\\" ] && break
    done
    echo \\\"CLIENT_PROC=\\\${client_comm}:\\\${client_pid}\\\"
    echo \\\"SESSION_BUS_ENV=\\\$bus_env\\\"
    if [ -z \\\"\\\$bus_env\\\" ]; then
      echo \\\"LIST_ERR=missing_session_bus_env\\\"
      exit 0
    fi
    export DBUS_SESSION_BUS_ADDRESS=\\\"\\\$bus_env\\\"
    out=\\\"\\\"
    rc=1
    mode=\\\"none\\\"
    for _ in 1 2 3 4 5; do
      if command -v busctl >/dev/null 2>&1; then
        mode=busctl
        if out=\\\$(busctl --user --json=short call org.freedesktop.systemd1 /org/freedesktop/systemd1 org.freedesktop.systemd1.Manager ListUnits 2>&1); then
          rc=0
          break
        fi
      elif command -v gdbus >/dev/null 2>&1; then
        mode=gdbus
        if out=\\\$(gdbus call --session --dest org.freedesktop.systemd1 --object-path /org/freedesktop/systemd1 --method org.freedesktop.systemd1.Manager.ListUnits 2>&1); then
          rc=0
          break
        fi
      else
        out=\\\"neither busctl nor gdbus found\\\"
        break
      fi
      sleep 1
    done
    echo \\\"CALL_MODE=\\\$mode\\\"
    echo \\\"CALL_RC=\\\$rc\\\"
    echo \\\"CALL_OUT=\\\$out\\\"
    if command -v busctl >/dev/null 2>&1; then
      owner=\\\$(busctl --user list 2>/dev/null | grep -E \\\"^org\\\\.freedesktop\\\\.systemd1[[:space:]]\\\" | head -n 1 || true)
      echo \\\"SHIM_OWNER=\\\$owner\\\"
    fi
  \"
'" | tr -d '\r')

client_proc=$(sed -n 's/^CLIENT_PROC=//p' <<<"$probe_out" | head -n 1)
bus_env=$(sed -n 's/^SESSION_BUS_ENV=//p' <<<"$probe_out" | head -n 1)
call_mode=$(sed -n 's/^CALL_MODE=//p' <<<"$probe_out" | head -n 1)
call_rc=$(sed -n 's/^CALL_RC=//p' <<<"$probe_out" | head -n 1)
call_out=$(sed -n 's/^CALL_OUT=//p' <<<"$probe_out" | head -n 1)
shim_owner=$(sed -n 's/^SHIM_OWNER=//p' <<<"$probe_out" | head -n 1)

activated=0
units=0
if [[ "$call_rc" = "0" ]]; then
  parsed=$(python3 -I - "$call_mode" "$call_out" <<'PY'
import json, re, sys
mode, out = sys.argv[1], sys.argv[2]
if mode == "busctl":
    obj = json.loads(out)
    arr = obj.get("data", [[]])[0]
    if not isinstance(arr, list):
        sys.exit(1)
    print(len(arr))
elif mode == "gdbus":
    if "a(ssssssouso) []" in out:
        print(0)
    else:
        # Count unit tuples in GVariant output: ('name', 'desc', ...)
        print(len(re.findall(r"\('[^']+',\s*'[^']*',", out)))
else:
    sys.exit(1)
PY
  ) && {
    activated=1
    units="$parsed"
  } || true
fi

# Also require a real active bus owner when busctl is available (not still '(activatable)').
if [[ "$activated" = "1" && "$call_mode" = "busctl" ]]; then
  if [[ -z "$shim_owner" ]] || grep -q '(activatable)' <<<"$shim_owner"; then
    activated=0
  fi
fi

echo "CLIENT_PROC=$client_proc"
echo "SHIM_OWNER=$shim_owner"
echo "SESSION_BUS_ENV=$bus_env"
echo "SHIM_ACTIVATED=$activated"
echo "SHIM_UNITS=$units"

if [[ -z "$bus_env" || "$activated" != "1" ]]; then
  echo "CALL_MODE=$call_mode CALL_RC=$call_rc CALL_OUT=$call_out" >&2
  "${ADB[@]}" shell "run-as $PKG tail -30 files/rootfs/tmp/lodos-desk/init.log 2>/dev/null" | tr -d '\r' >&2 || true
  exit 1
fi
