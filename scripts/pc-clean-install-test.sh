#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Clean install without a phone: release rootfs archive -> the app's extractor -> the app's own install scripts
# (exported by DesktopProvisionerTest) in proot -> init starts the desktop target under a headless compositor.
# Not covered: Android itself, tawcroot, arm64, the GPU drivers.
# Usage: scripts/pc-clean-install-test.sh [--keep | --boot-only]   (--boot-only: step 4 again on a kept rootfs; needs network, about 4 GB; result: CLEAN_INSTALL_OK / FAIL)
# Needs: pc
set -euo pipefail
cd "$(dirname "$0")/.."
source orch/env.sh
KEEP=0; BOOT_ONLY=0
case "${1:-}" in --keep) KEEP=1;; --boot-only) KEEP=1; BOOT_ONLY=1;; '') ;; *) echo "usage: $0 [--keep|--boot-only]" >&2; exit 2;; esac
W=$PWD/build/clean-install; RFS=$W/rootfs; ARCHIVE=build/release/debian-trixie-x86_64.tar.gz
fail() { echo "CLEAN_INSTALL_FAIL: $*" >&2; exit 1; }
export PC_GUEST_ROOTFS=$RFS PC_BACKEND=proot

install_all() {
[[ -f "$ARCHIVE" ]] || fail "missing $ARCHIVE (scripts/make-rootfs-release.sh)"
[[ -d "$W" ]] && { chmod -R u+rwX "$W"; rm -rf "$W"; }
mkdir -p "$W/steps" "$W/libs"
cleanup() { if ((!KEEP)) && [[ -d "$RFS" ]]; then chmod -R u+rwX "$RFS"; rm -rf "$RFS"; fi; }
trap cleanup EXIT

# 1. the archive must be the one the app downloads
want=$(python3 -c 'import json;print(json.load(open("android/app/src/main/assets/rootfs-manifest.json"))["x86_64"]["sha256"])')
[[ "$(sha256sum "$ARCHIVE" | cut -d' ' -f1)" == "$want" ]] || fail "archive does not match rootfs-manifest.json"

# 2. the app's extractor
T=x86_64-unknown-linux-gnu
cargo build -q --release --target $T --manifest-path native/lodos-rootfs/Cargo.toml --target-dir "$PWD/build/target-clean-install" --bin lodos-rootfs
"build/target-clean-install/$T/release/lodos-rootfs" extract "$ARCHIVE" "$RFS" > "$W/extract.log"
[[ -f "$RFS/etc/debian_version" ]] || fail "extraction"
[[ ! -e "$RFS/usr/bin/phoc" ]] || echo "note: the archive already holds the desktop"

# 3. the app's install steps, in the app's order
bash scripts/build-init.sh x86_64 > "$W/init-build.log" 2>&1 || fail "init build, see $W/init-build.log"
install -m755 build/init/x86_64/lodos-init "$W/libs/liblodos_init.so"
install -m755 build/init/x86_64/systemctl "$W/libs/liblodos_systemctl.so"
echo | clang -shared -x c - -o "$W/libs/liblodos_elogind_shim.so" # the real one is aarch64-only
gradle_export() { (cd android && ./gradlew --console=plain -q -PskipNative=true :app:testDebugUnitTest --rerun --tests '*DesktopProvisionerTest'); }
LODOS_PROVISION_OUT="$W/steps" gradle_export || fail "script export"
for s in "$W"/steps/*.sh; do
  n=$(basename "$s" .sh); t0=$SECONDS
  if bash scripts/pc-guest.sh run /bin/sh -c "$(cat "$s")" > "$W/$n.log" 2>&1; then rc=0; else rc=$?; fi
  echo "step $n rc=$rc $((SECONDS - t0))s progress_lines=$(grep -cE '^(dl|pm)status:' "$W/$n.log" || true)"
  ((rc == 0)) || { grep -E '^(E:|dpkg: error)' "$W/$n.log" | head -5; fail "step $n"; }
done
LODOS_PROVISION_OUT="$W/steps" LODOS_PROVISION_ROOTFS="$RFS" LODOS_PROVISION_LIBS="$W/libs" gradle_export || fail "runtime install"
}
if ((BOOT_ONLY)); then [[ -d "$RFS" ]] || fail "no kept rootfs in $W"; else install_all; fi

# 4. init brings up the desktop target
#    (uid 1000 as on the phone; weston from build/pc-rootfs stands in for the Android display)
H=$W/host-xdg; rm -f "$RFS/tmp/lodos-desk/init.log"; mkdir -p "$H" "$RFS/run/lodos" "$RFS/run/lodos-host" "$RFS/run/dbus" "$RFS/tmp/lodos-desk"; chmod 700 "$H" "$RFS/run/lodos"
[[ -x build/pc-rootfs/usr/bin/weston ]] || fail "build/pc-rootfs has no weston (scripts/pc-guest.sh setup)"
XDG_RUNTIME_DIR=$H PC_GUEST_ROOTFS=$PWD/build/pc-rootfs bash scripts/pc-guest.sh run \
  weston --backend=headless --width=720 --height=1440 --socket=wayland-0 --idle-time=0 > "$W/weston.log" 2>&1 & HOST=$!
INIT=
cleanup_boot() {
  [[ -n "$INIT" ]] && kill "$INIT" 2>/dev/null
  for _ in $(seq 40); do [[ -d "/proc/${INIT:-none}" ]] || break; sleep 0.1; done
  kill "$HOST" 2>/dev/null || true
  ((BOOT_ONLY)) || cleanup
}
trap cleanup_boot EXIT
for _ in $(seq 100); do [[ -S "$H/wayland-0" ]] && break; sleep 0.1; done
[[ -S "$H/wayland-0" ]] || fail "weston did not start, see $W/weston.log"
printf '[core]\nxwayland=false\n[output:WL-1]\nmode=720x1440\nscale=2\n' > "$RFS/tmp/lodos-desk-phoc.ini"
XDG_RUNTIME_DIR=$H GUEST_UID=1000 EXTRA_BINDS="-b $H:/run/lodos-host" bash scripts/pc-guest.sh run \
  env XDG_RUNTIME_DIR=/run/lodos WAYLAND_DISPLAY=/run/lodos-host/wayland-0 WLR_BACKENDS=wayland WLR_RENDERER=pixman \
  /sbin/lodos-init --target=lodos-phosh.target --log=/tmp/lodos-desk/init.log --stop-timeout-ms=3000 > "$W/boot.log" 2>&1 & INIT=$!
LOG=$RFS/tmp/lodos-desk/init.log
started() { sed -nE "s/.*started $1 .*pid=(Some\()?([0-9]+).*/\2/p" "$LOG" 2>/dev/null | tail -n 1; }
for _ in $(seq 60); do [[ -n "$(started lodos-phosh.service)" ]] && break; sleep 0.5; done
P=$(started lodos-phosh.service); [[ -n "$P" ]] || { tail -n 30 "$LOG"; fail "phosh did not start"; }
sleep 15
grep -E 'unit lodos-(phoc|phosh).service .*exited' "$LOG" && fail "the desktop restarted within 15 s"
for u in lodos-phoc lodos-phosh; do [[ -d "/proc/$(started $u.service)" ]] || fail "$u is not running"; done
[[ -S "$RFS/run/lodos/wayland-0" ]] || fail "phoc has no socket"
echo "desktop up: phoc and phosh stable for 15 s"
echo "CLEAN_INSTALL_OK size=$(du -sm "$RFS" 2>/dev/null | cut -f1)MB"
