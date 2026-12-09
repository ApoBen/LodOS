#!/usr/bin/env bash
# T403: out-of-guest PC bwrap request forwarded to a sibling proot.
# Usage: scripts/flatpak-spawner-selftest.sh (no args; needs scripts/pc-guest.sh setup + scripts/build-proot-pc.sh)
# Needs: pc
# T403: out-of-guest PC bwrap request forwarded to a sibling proot.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
RFS=$ROOT/build/pc-rootfs
PROOT=$ROOT/build/proot/x86_64/proot
STATE=$ROOT/build/T403-spawner
SOCKET_HOST=$RFS/tmp/lodos-bwrap-spawner.sock
SOCKET_GUEST=/tmp/lodos-bwrap-spawner.sock
GUEST_SHIM=/tmp/lodos-droiddeck-bwrap
[ -x "$RFS/bin/sh" ] || { echo "PC guest missing; run scripts/pc-guest.sh setup" >&2; exit 1; }
[ -x "$PROOT" ] || { echo "PC proot missing; run scripts/build-proot-pc.sh" >&2; exit 1; }
mkdir -p "$STATE" "$RFS/tmp"
cp native/flatpak-bwrap/droiddeck-bwrap "$RFS$GUEST_SHIM"
chmod 755 "$RFS$GUEST_SHIM"
python3 native/flatpak-bwrap/lodos-bwrap-spawner.py "$SOCKET_HOST" "$RFS" "$PROOT" >"$STATE/spawner.log" 2>&1 &
SPAWNER_PID=$!
cleanup() {
  kill "$SPAWNER_PID" 2>/dev/null || true
  wait "$SPAWNER_PID" 2>/dev/null || true
  rm -f "$SOCKET_HOST" "$RFS$GUEST_SHIM"
  rm -rf "$STATE"
}
trap cleanup EXIT
for _ in $(seq 1 100); do [ -S "$SOCKET_HOST" ] && break; sleep 0.05; done
[ -S "$SOCKET_HOST" ] || { echo "spawner did not create socket" >&2; exit 1; }
run_guest() {
  bash scripts/pc-guest.sh run /usr/bin/env "DROIDDECK_BWRAP_SOCKET=$SOCKET_GUEST" "$GUEST_SHIM" "$@"
}
OUT=$(run_guest --ro-bind / / --dev /dev --proc /proc -- /bin/echo LODOS_SPAWN_OK)
[ "$OUT" = LODOS_SPAWN_OK ] || { echo "unexpected stdout: $OUT" >&2; exit 1; }
run_guest --ro-bind / / --dev /dev --proc /proc -- /bin/false >/dev/null 2>&1 && { echo "false unexpectedly succeeded" >&2; exit 1; } || RC=$?
[ "${RC:-0}" = 1 ] || { echo "exit passthrough was ${RC:-unset}" >&2; exit 1; }
START=$(date +%s%N)
for _ in $(seq 1 20); do
  [ "$(run_guest --ro-bind / / --dev /dev --proc /proc -- /bin/true)" = "" ]
done
END=$(date +%s%N)
AVG=$(( (END - START) / 1000000 / 20 ))
echo "SPAWN_OK=1 EXIT_PASSTHROUGH=1 SPAWN_MS_AVG=$AVG"
