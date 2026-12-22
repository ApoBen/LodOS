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

# 4. init brings up the desktop target with the app's own session script
#    (uid 1000 as on the phone; weston from build/pc-rootfs stands in for the Android display)
H=$W/host-xdg; LOG=$RFS/tmp/lodos-desk/init.log; SHOT=$W/desktop.png
[[ -x build/pc-rootfs/usr/bin/weston-screenshooter ]] || fail "build/pc-rootfs has no weston (scripts/pc-guest.sh setup)"
rm -rf "$H"; mkdir -p "$H" "$RFS/run/lodos" "$RFS/run/lodos-host" "$RFS/run/dbus" "$RFS/tmp/lodos-desk"; chmod 700 "$H" "$RFS/run/lodos"
[[ -f "$LOG" ]] && mv -f "$LOG" "$LOG.1"
INIT=; HOST=

# wait_for <seconds> <what> <command...>: polls the command; after the limit prints the logs and fails
wait_for() {
  local limit=$1 what=$2 end=$((SECONDS + $1)); shift 2
  until "$@" >/dev/null 2>&1; do
    if ((SECONDS >= end)); then
      for l in "$LOG" "$W/boot.log" "$W/weston.log"; do echo "== last lines of $l"; tail -n 25 "$l" 2>&1; done >&2
      fail "$what: not within $limit s"
    fi
    sleep 0.3
  done
}
# proot ignores SIGTERM: stop its guest process, then wait for proot; SIGKILL to proot also ends the guest (--kill-on-exit)
stop_guest() {
  local proot=$1; [[ -n "$proot" && -d "/proc/$proot" ]] || return 0
  pkill -TERM -P "$proot" || true
  for _ in $(seq 60); do [[ -d "/proc/$proot" ]] || return 0; sleep 0.1; done
  echo "guest of $proot ignored SIGTERM for 6 s, killing it" >&2
  pkill -KILL -P "$proot" || true; kill -KILL "$proot" 2>/dev/null || true
}
cleanup_boot() { local rc=$?; set +e; stop_guest "$INIT"; stop_guest "$HOST"; ((BOOT_ONLY)) || cleanup; exit "$rc"; }
trap cleanup_boot EXIT

export XDG_RUNTIME_DIR=$H
PC_GUEST_ROOTFS=$PWD/build/pc-rootfs bash scripts/pc-guest.sh run \
  weston --backend=headless --renderer=pixman --debug --width=720 --height=1440 --socket=wayland-0 --idle-time=0 > "$W/weston.log" 2>&1 & HOST=$!
wait_for 15 "weston" test -S "$H/wayland-0"
printf '[core]\nxwayland=false\n[output:WL-1]\nmode=720x1440\nscale=2\n' > "$RFS/tmp/lodos-desk-phoc.ini"
GUEST_UID=1000 EXTRA_BINDS="-b $H:/run/lodos-host" bash scripts/pc-guest.sh run \
  env XDG_RUNTIME_DIR=/run/lodos WAYLAND_DISPLAY=/run/lodos-host/wayland-0 WLR_BACKENDS=wayland WLR_RENDERER=pixman \
  GSK_RENDERER=cairo /sbin/lodos-init --target=lodos-phosh.target --log=/tmp/lodos-desk/init.log --stop-timeout-ms=3000 > "$W/boot.log" 2>&1 & INIT=$!
started() { sed -nE "s/.*started $1 .*pid=(Some\()?([0-9]+).*/\2/p" "$LOG" 2>/dev/null | tail -n 1; }
running() { [[ -n "$(started "$1")" && -d "/proc/$(started "$1")" ]]; }
# a process of this guest: its tracer is our proot
guest_has() { local p; for p in $(pgrep -x "$1"); do grep -qx "TracerPid:	$INIT" "/proc/$p/status" 2>/dev/null && return 0; done; return 1; }
wait_for 30 "phosh" running lodos-phosh.service
wait_for 30 "squeekboard (on-screen keyboard)" guest_has squeekboard
sleep 15
[[ -f "$LOG" ]] || fail "init.log disappeared while the desktop runs"
if grep -E 'unit lodos-(phoc|phosh).service .*exited' "$LOG"; then fail "the desktop restarted"; fi
for u in lodos-phoc lodos-phosh; do running $u.service || fail "$u is not running"; done

# what is on the screen, not only which processes live
shot() {
  rm -f "$1" build/pc-rootfs/root/wayland-screenshot-*.png
  WAYLAND_DISPLAY=wayland-0 PC_GUEST_ROOTFS=$PWD/build/pc-rootfs timeout 20 bash scripts/pc-guest.sh run weston-screenshooter > "$W/shot.log" 2>&1 || true
  mv build/pc-rootfs/root/wayland-screenshot-*.png "$1" 2>/dev/null || { tail -n 5 "$W/shot.log" >&2; fail "no screenshot"; }
}
shot "$SHOT"
colors=$(magick identify -format %k "$SHOT")
((colors > 200)) || fail "the screen is nearly empty ($colors colours), see $SHOT"
# the top bar shows nothing (PhoshTopBar.kt), but a tap on it still opens the quick settings
python3 scripts/wl-click.py "$RFS/run/lodos/wayland-0" 360 16 720 1440 || fail "tap on the top bar"
sleep 2; shot "$W/desktop-panel.png"
changed=$(magick "$SHOT" "$W/desktop-panel.png" -compose difference -composite -colorspace gray -threshold 5% -format '%[fx:int(mean*100)]' info:-)
((changed >= 15)) || fail "the top bar does not open the quick settings ($changed % of the screen changed)"
echo "desktop up: phoc, phosh, squeekboard; $colors colours on screen, $SHOT"
echo "CLEAN_INSTALL_OK size=$(du -sm "$RFS" 2>/dev/null | cut -f1)MB"
