#!/usr/bin/env bash
# T406: exercise a real Flatpak command through the sibling-proot spawner.
# Usage: scripts/flatpak-run-test.sh (no args; needs scripts/pc-guest.sh setup + scripts/build-proot-pc.sh)
# Needs: pc
# T406: exercise a real Flatpak command through the sibling-proot spawner.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
RFS=$ROOT/build/pc-rootfs
PROOT=$ROOT/build/proot/x86_64/proot
STATE=$ROOT/build/T406-spawner-$$
SOCKET_HOST=$RFS/tmp/lodos-flatpak-spawner-$$.sock
SOCKET_GUEST=/tmp/lodos-flatpak-spawner-$$.sock
RUN_DIR=/tmp/lodos-flatpak-runtime-$$
GUEST_SHIM=/usr/local/bin/lodos-droiddeck-bwrap-$$
SOCKET_CONFIG=/etc/lodos/bwrap-spawner.sock
SPAWNER_PID=
CONFIG_CREATED=0
mkdir -p "$STATE" "$RFS/tmp"
cleanup() {
  if [ -n "$SPAWNER_PID" ]; then
    kill "$SPAWNER_PID" 2>/dev/null || true
    wait "$SPAWNER_PID" 2>/dev/null || true
  fi
  rm -f "$SOCKET_HOST" "$RFS$GUEST_SHIM"
  rm -rf "$RFS$RUN_DIR"
  [ "$CONFIG_CREATED" = 0 ] || rm -f "$RFS$SOCKET_CONFIG"
  rm -rf "$STATE"
}
trap cleanup EXIT INT TERM

[ -x "$RFS/bin/sh" ] || { echo "PC guest missing; run scripts/pc-guest.sh setup" >&2; exit 1; }
[ -x "$PROOT" ] || { echo "PC proot missing; run scripts/build-proot-pc.sh" >&2; exit 1; }
mkdir -p "$RFS$RUN_DIR"
chmod 700 "$RFS$RUN_DIR"
cp native/flatpak-bwrap/droiddeck-bwrap "$RFS$GUEST_SHIM"
chmod 755 "$RFS$GUEST_SHIM"
[ ! -e "$RFS$SOCKET_CONFIG" ] || { echo "refusing to replace existing $SOCKET_CONFIG" >&2; exit 1; }
mkdir -p "$(dirname "$RFS$SOCKET_CONFIG")"
printf '%s\n' "$SOCKET_GUEST" > "$RFS$SOCKET_CONFIG"
CONFIG_CREATED=1

# Install Flatpak and its runtime in the guest. These are persistent guest packages.
scripts/pc-guest.sh run /bin/sh -ec '
  export DEBIAN_FRONTEND=noninteractive
  if ! dpkg-query -W -f="${Status}" flatpak 2>/dev/null | grep -q "install ok installed"; then
    apt-get update -q
    apt-get install -y -q --no-install-recommends flatpak
  fi
  flatpak --user remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
  flatpak --user install -y flathub org.freedesktop.Platform//24.08
'

python3 native/flatpak-bwrap/lodos-bwrap-spawner.py "$SOCKET_HOST" "$RFS" "$PROOT" >"$STATE/spawner.log" 2>&1 &
SPAWNER_PID=$!
for _ in $(seq 1 200); do [ -S "$SOCKET_HOST" ] && break; sleep 0.05; done
[ -S "$SOCKET_HOST" ] || { cat "$STATE/spawner.log" >&2; echo "spawner did not create socket" >&2; exit 1; }

START=$(date +%s%N)
if ! scripts/pc-guest.sh run /usr/bin/env \
  "DROIDDECK_BWRAP_SOCKET=$SOCKET_GUEST" \
  "FLATPAK_BWRAP=$GUEST_SHIM" \
  "XDG_RUNTIME_DIR=$RUN_DIR" \
  flatpak --user run --command=sh org.freedesktop.Platform//24.08 \
    -c 'echo LODOS_FP_OK; id -u; ls /usr/lib/os-release'; then
  cat "$STATE/spawner.log" >&2
  exit 1
fi
END=$(date +%s%N)
RUN_MS=$(( (END - START) / 1000000 ))
echo "FLATPAK_RUN=ok"
echo "RUN_MS=$RUN_MS"
