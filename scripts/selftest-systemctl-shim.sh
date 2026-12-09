#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T285 selftest: install the systemctl shim into a throwaway bwrap sandbox rootfs
# and exercise start/status/is-active/stop. Guest commands go through
# scripts/spike-sandbox.sh only (R78: private /proc, no host /proc or /run/user).
# Usage: scripts/selftest-systemctl-shim.sh (no args; creates a throwaway bwrap rootfs)
# Needs: pc
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SB="$ROOT/scripts/spike-sandbox.sh"
RFS=$("$SB" --make systemctl-shim)

"$ROOT/scripts/install-systemctl-shim.sh" "$RFS" >/dev/null

# bwrap maps our uid into the sandbox; the shim calls getpwuid, so the throwaway
# rootfs needs a name for it (the phone rootfs already has one).
uid=$(id -u)
awk -F: -v u="$uid" '$3==u{found=1} END{exit !found}' "$RFS/etc/passwd" ||
  echo "lodos:x:$uid:$uid:LodOS:/root:/bin/sh" >> "$RFS/etc/passwd"
awk -F: -v g="$uid" '$3==g{found=1} END{exit !found}' "$RFS/etc/group" ||
  echo "lodos:x:$uid:" >> "$RFS/etc/group"

UNIT_DIR="$RFS/etc/systemd/system"
mkdir -p "$UNIT_DIR"
cat > "$UNIT_DIR/lodos-test.service" <<'EOF'
[Unit]
Description=LodOS systemctl shim selftest

[Service]
Type=simple
ExecStart=/bin/sleep 300
EOF

out=$("$SB" "$RFS" /bin/sh -c '
  fail() { echo "SELFTEST: $*" >&2; exit 1; }
  systemctl start lodos-test || fail "start"
  [ "$(systemctl is-active lodos-test)" = active ] || fail "is-active after start"
  systemctl status lodos-test | grep -q "Active: active (running)" || fail "status"
  systemctl stop lodos-test || fail "stop"
  st=$(systemctl is-active lodos-test)
  [ "$st" = inactive ] || fail "is-active after stop: $st"
' 2>&1) || {
  echo "$out" | tail -30
  echo "SHIM_SELFTEST=fail"
  exit 1
}

echo "SHIM_SELFTEST=ok"
