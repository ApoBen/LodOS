#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Purpose: smoke-test the static aarch64 systemd-user-shim inside the phone proot guest.
# Usage: bash scripts/phone-systemd-shim-smoke.sh   (expects build/systemd-user-shim-aarch64; env: ANDROID_SERIAL)
# Needs: phone
# T306: Phone proot guest smoke test for static aarch64 systemd-user-shim.
# Pushes build/systemd-user-shim-aarch64 under /data/local/tmp/lodos/systemd-shim,
# runs inside the Debian guest via scripts/phone-run.sh on a private dbus-run-session
# (abstract socket, isolated servicedir), exercises D-Bus activation + gdbus/busctl calls,
# and prints SHIM_SMOKE=PASS|FAIL. Only stops its own saved PIDs (no pattern kills, R78).
set -euo pipefail
export LC_ALL=C

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
source orch/env.sh

SERIAL="${SERIAL:-${ANDROID_SERIAL:-$(adb get-serialno 2>/dev/null || true)}}"
if [ -z "$SERIAL" ]; then
  echo "FAIL: ANDROID_SERIAL not set (check orch/local/env) and no adb device found"
  echo "SHIM_SMOKE=FAIL"
  exit 1
fi
export ANDROID_SERIAL="$SERIAL"
ADB=(adb -s "$SERIAL")

SHIM_BIN="$ROOT/build/systemd-user-shim-aarch64"
if [ "${REBUILD:-0}" = 1 ] || [ ! -x "$SHIM_BIN" ]; then
  bash "$ROOT/scripts/build-systemd-shim.sh"
fi
test -x "$SHIM_BIN" || { echo "FAIL: missing $SHIM_BIN"; echo "SHIM_SMOKE=FAIL"; exit 1; }
file -L "$SHIM_BIN" | grep -q 'ARM aarch64.*statically linked' || {
  echo "FAIL: $SHIM_BIN is not a static aarch64 ELF: $(file -L "$SHIM_BIN")"
  echo "SHIM_SMOKE=FAIL"
  exit 1
}

# Ensure phone guest rootfs + proot exist (idempotent).
L=/data/local/tmp/lodos
if ! "${ADB[@]}" shell "test -x $L/rootfs/debian/bin/sh && test -x $L/proot/libproot.so" >/dev/null 2>&1; then
  bash "$ROOT/scripts/phone-rootfs.sh"
fi

# Push binary + guest smoke script under /data/local/tmp/lodos/systemd-shim only.
STAGE="$L/systemd-shim"
"${ADB[@]}" shell "mkdir -p $STAGE"

local_sha="$(sha256sum "$SHIM_BIN" | cut -d' ' -f1)"
remote_sha="$("${ADB[@]}" shell "sha256sum $STAGE/systemd-user-shim 2>/dev/null" | tr -d '\r' | cut -d' ' -f1 || true)"
if [ "$local_sha" != "$remote_sha" ]; then
  "${ADB[@]}" push "$SHIM_BIN" "$STAGE/systemd-user-shim" >/dev/null
fi
"${ADB[@]}" shell "chmod 755 $STAGE/systemd-user-shim"

TMP_GUEST_SCRIPT="$(mktemp)"
trap 'rm -f "$TMP_GUEST_SCRIPT"' EXIT

cat > "$TMP_GUEST_SCRIPT" <<'GUEST_EOF'
#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C

SHIM_BIN="/tmp/lodos-shim-bin/systemd-user-shim"
test -x "$SHIM_BIN" || { echo "FAIL: guest shim binary missing: $SHIM_BIN"; echo "SHIM_SMOKE=FAIL"; exit 1; }

for tool in dbus-run-session gdbus busctl; do
  command -v "$tool" >/dev/null 2>&1 || {
    echo "FAIL: missing guest tool: $tool"
    echo "SHIM_SMOKE=FAIL"
    exit 1
  }
done

WORK="$(mktemp -d /tmp/lodos-shim-smoke.XXXXXX)"
# Inner runner executed inside private dbus-run-session.
cat > "$WORK/inner.sh" <<'INNER_EOF'
#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C

WORK="$1"
SHIM_BIN="$2"
SHIM_PID=""
SVC_PID=""

cleanup() {
  if [ -n "$SVC_PID" ] && kill -0 "$SVC_PID" 2>/dev/null; then
    kill -TERM "$SVC_PID" 2>/dev/null || true
  fi
  if [ -n "$SHIM_PID" ] && kill -0 "$SHIM_PID" 2>/dev/null; then
    kill -TERM "$SHIM_PID" 2>/dev/null || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do
      kill -0 "$SHIM_PID" 2>/dev/null || break
      sleep 0.1
    done
    kill -KILL "$SHIM_PID" 2>/dev/null || true
  fi
}
trap cleanup EXIT

if [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ]; then
  echo "FAIL: no private DBUS_SESSION_BUS_ADDRESS"
  echo "SHIM_SMOKE=FAIL"
  exit 1
fi
case "$DBUS_SESSION_BUS_ADDRESS" in
  *"/run/user/"*)
    echo "FAIL: bus address points at /run/user: $DBUS_SESSION_BUS_ADDRESS"
    echo "SHIM_SMOKE=FAIL"
    exit 1
    ;;
esac
echo "ok: private bus $DBUS_SESSION_BUS_ADDRESS"

DEST="org.freedesktop.systemd1"
OBJ="/org/freedesktop/systemd1"
MGR="org.freedesktop.systemd1.Manager"
call() { gdbus call --session --dest "$DEST" --object-path "$OBJ" --method "$MGR.$1" "${@:2}"; }
prop() { gdbus call --session --dest "$DEST" --object-path "$OBJ" --method org.freedesktop.DBus.Properties.Get "$MGR" "$1"; }

fail=0
check() {
  local label="$1" haystack="$2" needle="$3"
  if grep -qF -- "$needle" <<<"$haystack"; then
    echo "PASS: $label"
  else
    echo "FAIL: $label -- got: $haystack"
    fail=1
  fi
}

# 0. D-Bus activation: first call to org.freedesktop.systemd1 activates systemd-user-shim via servicedir.
r="$(prop Version 2>&1 || true)"
check "dbus-activation Properties.Get Version -> string" "$r" "(<'"

r="$(gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
  --method org.freedesktop.DBus.NameHasOwner "$DEST" 2>&1 || true)"
check "dbus-activation NameHasOwner -> true" "$r" "true"

pid_out="$(gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
  --method org.freedesktop.DBus.GetConnectionUnixProcessID "$DEST" 2>&1 || true)"
SHIM_PID="$(sed -n 's/.*uint32 \([0-9][0-9]*\).*/\1/p' <<<"$pid_out")"
if [ -n "$SHIM_PID" ] && kill -0 "$SHIM_PID" 2>/dev/null; then
  echo "PASS: activated shim pid=$SHIM_PID alive"
else
  echo "FAIL: could not resolve live shim pid -- got: $pid_out"
  fail=1
fi

# 1. GetUnit unknown -> NoSuchUnit (T304); known-not-running -> object path; StartUnit unknown -> FileNotFound.
r="$(call GetUnit "'nope.service'" 2>&1 || true)"
check "GetUnit unknown -> NoSuchUnit" "$r" "org.freedesktop.systemd1.Error.NoSuchUnit"

r="$(call GetUnit "'lodos-smoke.service'" 2>&1 || true)"
check "GetUnit known-not-running -> object path" "$r" "/org/freedesktop/systemd1/unit/"

r="$(call StartUnit "'nope.service'" "'replace'" 2>&1 || true)"
check "StartUnit unknown -> FileNotFound" "$r" "FileNotFound"

r="$(call StartUnit "'nope.target'" "'fail'" 2>&1 || true)"
check "StartUnit unknown target -> FileNotFound" "$r" "FileNotFound"

# 2. StartUnit fixture -> job path + spawns child of shim.
r="$(call StartUnit "'lodos-smoke.service'" "'replace'" 2>&1 || true)"
check "StartUnit lodos-smoke.service -> job path" "$r" "/org/freedesktop/systemd1/job/"
for _ in $(seq 1 30); do
  if [ -n "$SHIM_PID" ]; then
    SVC_PID="$(pgrep -P "$SHIM_PID" -f 'sleep 300' 2>/dev/null | head -n1 || true)"
  fi
  [ -n "$SVC_PID" ] && break
  sleep 0.1
done
if [ -n "$SVC_PID" ] && kill -0 "$SVC_PID" 2>/dev/null; then
  echo "PASS: StartUnit spawned child of shim (pid=$SVC_PID)"
else
  echo "FAIL: StartUnit did not spawn child of shim (shim_pid=$SHIM_PID)"
  fail=1
fi

# 3. GetUnit running unit -> object path + ActiveState active.
r="$(call GetUnit "'lodos-smoke.service'" 2>&1 || true)"
check "GetUnit running unit -> object path" "$r" "/org/freedesktop/systemd1/unit/"

r="$(gdbus call --session --dest "$DEST" --object-path /org/freedesktop/systemd1/unit/lodos_2dsmoke_2eservice \
  --method org.freedesktop.DBus.Properties.Get org.freedesktop.systemd1.Unit ActiveState 2>&1 || true)"
check "Unit ActiveState -> active" "$r" "active"

# 4. StartTransientUnit (T299) + transient scope tracking (T310: GetUnit/ActiveState/ListUnits/KillUnit/StopUnit).
r="$(call StartTransientUnit "'lodos-smoke-tr.scope'" "'replace'" "@a(sv) []" "@a(sa(sv)) []" 2>&1 || true)"
check "StartTransientUnit scope -> job path" "$r" "/org/freedesktop/systemd1/job/"

r="$(call GetUnit "'lodos-smoke-tr.scope'" 2>&1 || true)"
check "GetUnit transient scope -> object path" "$r" "/org/freedesktop/systemd1/unit/"

r="$(gdbus call --session --dest "$DEST" --object-path /org/freedesktop/systemd1/unit/lodos_2dsmoke_2dtr_2escope \
  --method org.freedesktop.DBus.Properties.Get org.freedesktop.systemd1.Unit ActiveState 2>&1 || true)"
check "transient scope ActiveState -> active" "$r" "active"

r="$(call ListUnits 2>&1 || true)"
check "ListUnits contains transient scope" "$r" "lodos-smoke-tr.scope"

r="$(call StartTransientUnit "'lodos-kill-tr.scope'" "'replace'" "@a(sv) []" "@a(sa(sv)) []" 2>&1 || true)"
check "StartTransientUnit kill fixture -> job path" "$r" "/org/freedesktop/systemd1/job/"

r="$(call KillUnit "'lodos-kill-tr.scope'" "'all'" "15" 2>&1 || true)"
check "KillUnit transient scope -> empty reply" "$r" "()"

r="$(call GetUnit "'lodos-kill-tr.scope'" 2>&1 || true)"
check "GetUnit after KillUnit -> NoSuchUnit" "$r" "org.freedesktop.systemd1.Error.NoSuchUnit"

r="$(call StopUnit "'lodos-smoke-tr.scope'" "'replace'" 2>&1 || true)"
check "StopUnit transient scope -> job path" "$r" "/org/freedesktop/systemd1/job/"

r="$(call GetUnit "'lodos-smoke-tr.scope'" 2>&1 || true)"
check "GetUnit after StopUnit -> NoSuchUnit" "$r" "org.freedesktop.systemd1.Error.NoSuchUnit"

# 5. SetEnvironment / ResetFailed / UnsetAndSetEnvironment / Manager properties (T299/T307).
r="$(call SetEnvironment "@as ['LODOS_T306=1']" 2>&1 || true)"
check "SetEnvironment -> empty reply" "$r" "()"

r="$(call ResetFailed 2>&1 || true)"
check "ResetFailed -> empty reply" "$r" "()"

r="$(call UnsetAndSetEnvironment "@as ['LODOS_T306']" "@as ['LODOS_T306_ENV=ok']" 2>&1 || true)"
check "UnsetAndSetEnvironment -> empty reply" "$r" "()"

r="$(prop Features 2>&1 || true)"
check "Properties.Get Features -> string" "$r" "(<'"

r="$(gdbus call --session --dest "$DEST" --object-path "$OBJ" \
  --method org.freedesktop.DBus.Properties.GetAll "$MGR" 2>&1 || true)"
check "Properties.GetAll has Version" "$r" "'Version'"

# 5b. Manager env propagates to spawned unit.
r="$(call StartUnit "'lodos-env.service'" "'replace'" 2>&1 || true)"
check "StartUnit env fixture -> job path" "$r" "/org/freedesktop/systemd1/job/"
got=""
for _ in $(seq 1 30); do
  got="$(cat "$WORK/env.out" 2>/dev/null || true)"
  [ -n "$got" ] && break
  sleep 0.1
done
if [ "$got" = "ok" ]; then
  echo "PASS: SetEnvironment propagated to spawned unit (LODOS_T306_ENV=ok)"
else
  echo "FAIL: spawned unit saw LODOS_T306_ENV='$got' (want ok)"
  fail=1
fi
call StopUnit "'lodos-env.service'" "'replace'" >/dev/null 2>&1 || fail=1

# 6. busctl --user interop (GetUnit + StartTransientUnit + StopUnit).
r="$(busctl --user call "$DEST" "$OBJ" "$MGR" GetUnit s lodos-smoke.service 2>&1 || true)"
check "busctl GetUnit running -> object path" "$r" "/org/freedesktop/systemd1/unit/"

r="$(busctl --user call "$DEST" "$OBJ" "$MGR" GetUnit s nope-busctl.service 2>&1 || true)"
check "busctl GetUnit unknown -> not loaded" "$r" "Unit nope-busctl.service not loaded."

r="$(busctl --user call "$DEST" "$OBJ" "$MGR" StartTransientUnit 'ssa(sv)a(sa(sv))' lodos-busctl.scope replace 0 0 2>&1 || true)"
check "busctl StartTransientUnit -> job path" "$r" "/org/freedesktop/systemd1/job/"

busctl --user call "$DEST" "$OBJ" "$MGR" StopUnit ss lodos-busctl.scope replace >/dev/null 2>&1 || fail=1

# 7. StopUnit terminates child we started.
call StopUnit "'lodos-smoke.service'" "'replace'" >/dev/null 2>&1 || fail=1
for _ in $(seq 1 20); do
  [ -n "$SVC_PID" ] && kill -0 "$SVC_PID" 2>/dev/null || break
  sleep 0.1
done
if [ -n "$SVC_PID" ] && kill -0 "$SVC_PID" 2>/dev/null; then
  echo "FAIL: child $SVC_PID still alive after StopUnit"
  fail=1
else
  echo "PASS: StopUnit reaped child"
  SVC_PID=""
fi

# 8. Shim still alive after all calls.
if [ -n "$SHIM_PID" ] && kill -0 "$SHIM_PID" 2>/dev/null; then
  echo "PASS: shim alive after all calls (pid=$SHIM_PID)"
else
  echo "FAIL: shim died during test"
  fail=1
fi

if [ "$fail" = 0 ]; then
  echo "SHIM_SMOKE=PASS"
else
  echo "SHIM_SMOKE=FAIL"
  exit 1
fi
INNER_EOF
chmod 755 "$WORK/inner.sh"

# Throwaway XDG_CONFIG_HOME unit fixtures + isolated D-Bus activation service file.
mkdir -p "$WORK/cfg/systemd/user" "$WORK/dbus-services"
cat > "$WORK/cfg/systemd/user/lodos-smoke.service" <<'EOF'
[Unit]
Description=LodOS T306 phone smoke service

[Service]
ExecStart=/bin/sleep 300
EOF
cat > "$WORK/cfg/systemd/user/lodos-env.service" <<EOF
[Service]
ExecStart=/bin/sh -c 'printf %s "\$LODOS_T306_ENV" > $WORK/env.out; exec /bin/sleep 300'
EOF
cat > "$WORK/dbus-services/org.freedesktop.systemd1.service" <<EOF
[D-BUS Service]
Name=org.freedesktop.systemd1
Exec=$SHIM_BIN
EOF

# Private session bus config using a unique abstract socket (works at Android shell uid under SELinux).
cat > "$WORK/session.conf" <<EOF
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN"
 "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig>
  <type>session</type>
  <listen>unix:abstract=/tmp/lodos-shim-smoke-$$</listen>
  <servicedir>$WORK/dbus-services</servicedir>
  <policy context="default">
    <allow send_destination="*" eavesdrop="true"/>
    <allow eavesdrop="true"/>
    <allow own="*"/>
  </policy>
</busconfig>
EOF

cleanup_outer() { rm -rf "$WORK"; }
trap cleanup_outer EXIT

export XDG_CONFIG_HOME="$WORK/cfg"
dbus-run-session --config-file "$WORK/session.conf" -- "$WORK/inner.sh" "$WORK" "$SHIM_BIN"
GUEST_EOF

"${ADB[@]}" push "$TMP_GUEST_SCRIPT" "$STAGE/guest-smoke.sh" >/dev/null
"${ADB[@]}" shell "chmod 755 $STAGE/guest-smoke.sh"

EXTRA_BINDS="-b $STAGE:/tmp/lodos-shim-bin" \
  bash "$ROOT/scripts/phone-run.sh" "/bin/bash /tmp/lodos-shim-bin/guest-smoke.sh"
