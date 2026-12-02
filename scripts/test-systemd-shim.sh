#!/bin/bash
# T301: smoke test for patched systemd-user-shim (org.freedesktop.systemd1) on a PRIVATE session bus.
# Runs only under dbus-run-session (never the host bus). Shim is stopped by saved pid only (R78: no pkill by name).
set -euo pipefail
export LC_ALL=C

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SHIM_SRC="$ROOT/third_party/src/systemd-user-shim"
SHIM_BIN="$SHIM_SRC/target/release/systemd-user-shim"

if [ -z "${LODOS_SHIM_PRIVATE:-}" ]; then
  # Re-exec inside a private bus; the host session bus is never touched.
  export LODOS_SHIM_PRIVATE=1
  exec dbus-run-session -- "$0" "$@"
fi

if [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ]; then echo "FAIL: no private bus"; exit 1; fi
case "$DBUS_SESSION_BUS_ADDRESS" in *"/run/user/"*) echo "FAIL: bus address points at host /run/user"; exit 1;; esac

(cd "$SHIM_SRC" && cargo build -q --release)
test -x "$SHIM_BIN" || { echo "FAIL: shim binary missing"; exit 1; }

WORK="$(mktemp -d)"
SHIM_PID=""
cleanup() {
  # Stop only the unit we started and the shim we spawned, by saved pid.
  if [ -n "$SHIM_PID" ] && kill -0 "$SHIM_PID" 2>/dev/null; then
    kill -TERM "$SHIM_PID" 2>/dev/null || true
    wait "$SHIM_PID" 2>/dev/null || true
  fi
  rm -rf "$WORK"
}
trap cleanup EXIT

# Unit fixture in a throwaway XDG_CONFIG_HOME (registry checks it first).
mkdir -p "$WORK/cfg/systemd/user"
cat > "$WORK/cfg/systemd/user/lodos-smoke.service" <<'EOF'
[Unit]
Description=LodOS T301 smoke service

[Service]
ExecStart=/bin/sleep 300
EOF
# Env fixture (T307): writes $LODOS_T307 as seen by the spawned process. Unquoted heredoc: \$ stays literal.
cat > "$WORK/cfg/systemd/user/lodos-env.service" <<EOF
[Service]
ExecStart=/bin/sh -c 'printf %s "\$LODOS_T307" > $WORK/env.out; exec sleep 300'
EOF
export XDG_CONFIG_HOME="$WORK/cfg"
# T311 target fixture in an extra dir selected by SYSTEMD_UNIT_PATH. Like systemd, the
# variable replaces the default search path, so it must list the XDG fixture dir too.
mkdir -p "$WORK/units"
cat > "$WORK/units/lodos-target.target" <<'EOF'
[Unit]
Description=LodOS T311 target
Wants=lodos-wanted.service
EOF
cat > "$WORK/units/lodos-wanted.service" <<'EOF'
[Service]
Type=simple
ExecStart=/bin/sleep 311
EOF
export SYSTEMD_UNIT_PATH="$WORK/cfg/systemd/user:$WORK/units"

"$SHIM_BIN" --debug >"$WORK/shim.log" 2>&1 &
SHIM_PID=$!

DEST=org.freedesktop.systemd1
OBJ=/org/freedesktop/systemd1
MGR=org.freedesktop.systemd1.Manager
call() { gdbus call --session --dest "$DEST" --object-path "$OBJ" --method "$MGR.$1" "${@:2}"; }

# Wait for the name to be claimed (max ~15s).
up=0
for _ in $(seq 1 150); do
  if gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
       --method org.freedesktop.DBus.NameHasOwner "$DEST" 2>/dev/null | grep -q true; then up=1; break; fi
  sleep 0.1
done
[ "$up" = 1 ] || { echo "FAIL: $DEST not on private bus"; cat "$WORK/shim.log"; exit 1; }
echo "ok: name claimed on private bus"

fail=0
check() { # check <label> <haystack> <needle>
  if grep -qF -- "$3" <<<"$2"; then echo "PASS: $1"; else echo "FAIL: $1 -- got: $2"; fail=1; fi
}

# 1. GetUnit on an unknown unit -> NoSuchUnit (T304). StartUnit on unknown: FileNotFound.
r="$(call GetUnit "'nope.service'" 2>&1 || true)"
check "GetUnit unknown -> NoSuchUnit" "$r" "org.freedesktop.systemd1.Error.NoSuchUnit"
# GetUnit on a known fixture that is not running yet -> object path (not NoSuchUnit)
r="$(call GetUnit "'lodos-smoke.service'")"
check "GetUnit known-not-running -> object path" "$r" "/org/freedesktop/systemd1/unit/"
r="$(call StartUnit "'nope.service'" "'replace'" 2>&1 || true)"
check "StartUnit unknown -> FileNotFound error" "$r" "FileNotFound"
# T308: gnome-session starts its session target; an unknown target must fail (not fake success)
r="$(call StartUnit "'nope.target'" "'fail'" 2>&1 || true)"
check "StartUnit unknown target -> FileNotFound error" "$r" "FileNotFound"

# 2. StartUnit on the fixture service -> job object path.
r="$(call StartUnit "'lodos-smoke.service'" "'replace'")"
check "StartUnit lodos-smoke.service -> job path" "$r" "/org/freedesktop/systemd1/job/"
sleep 1
svc_pid="$(pgrep -P "$SHIM_PID" -f 'sleep 300' || true)"
if [ -n "$svc_pid" ]; then echo "PASS: StartUnit spawned child of shim ($svc_pid)"; else echo "FAIL: no child of shim"; fail=1; fi

# 3. GetUnit on the running unit -> object path.
r="$(call GetUnit "'lodos-smoke.service'")"
check "GetUnit running unit -> object path" "$r" "/org/freedesktop/systemd1/unit/"

# 3b. StartUnit on a target WITH a unit file starts its Wants= services (T311, patch 0006).
r="$(call StartUnit "'lodos-target.target'" "'replace'")"
check "StartUnit target -> job path" "$r" "/org/freedesktop/systemd1/job/"
sleep 1
wanted_pid="$(pgrep -P "$SHIM_PID" -f 'sleep 311' || true)"
if [ -n "$wanted_pid" ]; then echo "PASS: Wants= service spawned by StartUnit target ($wanted_pid)"; else echo "FAIL: Wants= service not spawned"; fail=1; fi
r="$(call GetUnit "'lodos-wanted.service'")"
check "GetUnit Wants= service -> object path" "$r" "/org/freedesktop/systemd1/unit/"
r="$(gdbus call --session --dest "$DEST" --object-path /org/freedesktop/systemd1/unit/lodos_2dwanted_2eservice \
     --method org.freedesktop.DBus.Properties.Get org.freedesktop.systemd1.Unit ActiveState)"
check "Wants= service ActiveState -> active" "$r" "active"
r="$(call GetUnit "'lodos-target.target'")"
check "GetUnit target -> object path" "$r" "/org/freedesktop/systemd1/unit/"
tprop() { gdbus call --session --dest "$DEST" --object-path /org/freedesktop/systemd1/unit/lodos_2dtarget_2etarget \
     --method org.freedesktop.DBus.Properties.Get org.freedesktop.systemd1.Unit ActiveState; }
r="$(tprop)"
check "started target ActiveState -> active" "$r" "'active'"
r="$(call ListUnits)"
check "ListUnits contains started target" "$r" "lodos-target.target"
call StopUnit "'lodos-target.target'" "'replace'" >/dev/null || fail=1
r="$(tprop)"
check "stopped target ActiveState -> inactive" "$r" "'inactive'"

# 4. StartTransientUnit (scope stub, T299 patch) + transient scope tracking (T310, patch 0005).
r="$(call StartTransientUnit "'lodos-smoke-tr.scope'" "'replace'" "@a(sv) []" "@a(sa(sv)) []")"
check "StartTransientUnit scope -> job path" "$r" "/org/freedesktop/systemd1/job/"
r="$(call GetUnit "'lodos-smoke-tr.scope'" 2>&1 || true)"
check "GetUnit transient scope -> object path" "$r" "/org/freedesktop/systemd1/unit/"
r="$(gdbus call --session --dest "$DEST" --object-path /org/freedesktop/systemd1/unit/lodos_2dsmoke_2dtr_2escope \
     --method org.freedesktop.DBus.Properties.Get org.freedesktop.systemd1.Unit ActiveState)"
check "transient scope ActiveState -> active" "$r" "active"
r="$(call ListUnits)"
check "ListUnits contains transient scope" "$r" "lodos-smoke-tr.scope"
# KillUnit also drops a tracked transient scope.
r="$(call StartTransientUnit "'lodos-kill-tr.scope'" "'replace'" "@a(sv) []" "@a(sa(sv)) []")"
check "StartTransientUnit kill fixture -> job path" "$r" "/org/freedesktop/systemd1/job/"
r="$(call KillUnit "'lodos-kill-tr.scope'" "'all'" "15")"
check "KillUnit transient scope -> empty reply" "$r" "()"
r="$(call GetUnit "'lodos-kill-tr.scope'" 2>&1 || true)"
check "GetUnit after KillUnit -> NoSuchUnit" "$r" "org.freedesktop.systemd1.Error.NoSuchUnit"
# StopUnit on a tracked transient scope removes it.
call StopUnit "'lodos-smoke-tr.scope'" "'replace'" >/dev/null || fail=1
r="$(call GetUnit "'lodos-smoke-tr.scope'" 2>&1 || true)"
check "GetUnit after StopUnit -> NoSuchUnit" "$r" "org.freedesktop.systemd1.Error.NoSuchUnit"
r="$(call ListUnits)"
if grep -qF "lodos-smoke-tr.scope" <<<"$r"; then echo "FAIL: ListUnits still has stopped scope -- got: $r"; fail=1; else echo "PASS: stopped scope gone from ListUnits"; fi

# 5. SetEnvironment (T299 patch).
r="$(call SetEnvironment "@as ['LODOS_T301=1']")"
check "SetEnvironment -> empty reply" "$r" "()"

# 5b. ResetFailed, UnsetAndSetEnvironment, Manager properties (T307, patch 0003).
r="$(call ResetFailed)"
check "ResetFailed -> empty reply" "$r" "()"
r="$(call UnsetAndSetEnvironment "@as ['LODOS_T301']" "@as ['LODOS_T307=ok']")"
check "UnsetAndSetEnvironment -> empty reply" "$r" "()"
prop() { gdbus call --session --dest "$DEST" --object-path "$OBJ" --method org.freedesktop.DBus.Properties.Get "$MGR" "$1"; }
r="$(prop Version)"
check "Properties.Get Version -> string" "$r" "(<'"
r="$(prop Features)"
check "Properties.Get Features -> string" "$r" "(<'"
r="$(gdbus call --session --dest "$DEST" --object-path "$OBJ" --method org.freedesktop.DBus.Properties.GetAll "$MGR")"
check "Properties.GetAll has Version" "$r" "'Version'"

# 5c. SetEnvironment value reaches a unit spawned by StartUnit (T307 patch 0003).
r="$(call StartUnit "'lodos-env.service'" "'replace'")"
check "StartUnit env fixture -> job path" "$r" "/org/freedesktop/systemd1/job/"
got=""
for _ in $(seq 1 30); do
  got="$(cat "$WORK/env.out" 2>/dev/null || true)"
  [ -n "$got" ] && break
  sleep 0.1
done
if [ "$got" = "ok" ]; then echo "PASS: manager env reached spawned unit"; else echo "FAIL: spawned unit saw LODOS_T307='$got' (want ok)"; fail=1; fi
call StopUnit "'lodos-env.service'" "'replace'" >/dev/null || fail=1

# 6. StopUnit terminates the children we started.
call StopUnit "'lodos-wanted.service'" "'replace'" >/dev/null || fail=1
call StopUnit "'lodos-smoke.service'" "'replace'" >/dev/null || fail=1
sleep 1
if [ -n "$svc_pid" ] && kill -0 "$svc_pid" 2>/dev/null; then
  echo "FAIL: child $svc_pid still alive after StopUnit"; fail=1
else
  echo "PASS: StopUnit reaped child"
fi

# 7. Shim is still alive after all calls.
kill -0 "$SHIM_PID" 2>/dev/null || { echo "FAIL: shim died"; cat "$WORK/shim.log"; fail=1; }

[ "$fail" = 0 ] && echo "ALL PASS" || { echo "SOME FAILED"; tail -30 "$WORK/shim.log"; exit 1; }
