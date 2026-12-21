#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Purpose: list what a normal desktop Linux gives apps and whether the running LodOS session has it,
#   both in the guest session and inside a flatpak sandbox. Read-only; does not restart anything.
# Usage: bash scripts/phone-desktop-audit.sh   (env: FLATPAK_PROBE=<installed app id>, default Bazaar)
# Needs: phone with the LodOS desktop session running
# Output: CAP <where> <name> OK|MISSING|BROKEN <detail>; last line AUDIT_SUMMARY ok=N missing=N broken=N
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
source orch/env.sh >/dev/null 2>&1
source scripts/lib/app-guest.sh
PROBE_APP="${FLATPAK_PROBE:-io.github.kolunmi.Bazaar}"

# Runs in the guest (and again inside the sandbox): prints CAP lines for $WHERE.
read -r -d '' PROBE <<'EOF'
W=${WHERE:-guest}
cap() { echo "CAP $W $1 $2 ${3:-}"; }
bus() {  # bus name scope: activatable or owned on that bus
  if gdbus call --$1 --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
      --method org.freedesktop.DBus.ListActivatableNames 2>/dev/null | grep -q "'$2'" ||
     gdbus call --$1 --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
      --method org.freedesktop.DBus.ListNames 2>/dev/null | grep -q "'$2'"; then
    if timeout 10 gdbus introspect --$1 --dest "$2" --object-path "${3:-/}" >/dev/null 2>&1; then cap "$4" OK "$2"
    else cap "$4" BROKEN "$2 listed but does not answer"; fi
  else cap "$4" MISSING "$2"; fi
}
bus session org.freedesktop.portal.Desktop /org/freedesktop/portal/desktop portal-desktop
bus session org.freedesktop.portal.Documents /org/freedesktop/portal/documents portal-documents
bus session org.freedesktop.Notifications /org/freedesktop/Notifications notifications
bus session org.freedesktop.secrets /org/freedesktop/secrets secrets-keyring
bus session org.a11y.Bus /org/a11y/bus a11y-bus
bus system org.freedesktop.UPower /org/freedesktop/UPower upower
bus system org.freedesktop.login1 /org/freedesktop/login1 logind
bus system org.freedesktop.NetworkManager /org/freedesktop/NetworkManager networkmanager
bus system org.freedesktop.timedate1 /org/freedesktop/timedate1 timedate
bus system org.freedesktop.locale1 /org/freedesktop/locale1 locale1
bus system org.freedesktop.hostname1 /org/freedesktop/hostname1 hostname1
bus system org.freedesktop.UDisks2 /org/freedesktop/UDisks2 udisks
bus system org.freedesktop.PolicyKit1 /org/freedesktop/PolicyKit1/Authority polkit
# GPU: DRM render node (Chromium/Electron/Firefox GPU paths), Vulkan, EGL via GTK
if [ -e /dev/dri/renderD128 ]; then
  if (exec 3</dev/dri/renderD128) 2>/dev/null; then cap gpu-render-node OK /dev/dri/renderD128; else cap gpu-render-node BROKEN "renderD128 not openable"; fi
else cap gpu-render-node MISSING "/dev/dri/renderD128 ($(ls /dev/dri 2>/dev/null | tr '\n' ' '))"; fi
if command -v vulkaninfo >/dev/null; then
  d=$(timeout 30 vulkaninfo --summary 2>/dev/null | grep -m1 deviceName | sed 's/.*= //')
  [ -n "$d" ] && cap vulkan OK "$d" || cap vulkan BROKEN "vulkaninfo found no device"
fi
python3 - <<'PY' 2>/dev/null || echo "CAP $W python-probes BROKEN python3/gi missing"
import os, sys, tempfile, time
W = os.environ.get('WHERE', 'guest')
def cap(n, s, d=''): print(f'CAP {W} {n} {s} {d}', flush=True)
import gi
gi.require_version('Gio', '2.0'); gi.require_version('GLib', '2.0')
from gi.repository import Gio, GLib
# file change notification (GLib monitors -> inotify)
d = tempfile.mkdtemp(dir=os.path.expanduser('~/.cache') if os.path.isdir(os.path.expanduser('~/.cache')) else None)
try:
    m = Gio.File.new_for_path(d).monitor_directory(Gio.FileMonitorFlags.NONE, None)
    seen = []
    m.connect('changed', lambda *a: seen.append(a[3]))
    open(os.path.join(d, 'x'), 'w').write('x')
    ctx = GLib.MainContext.default(); t = time.time()
    while not seen and time.time() - t < 3: ctx.iteration(False); time.sleep(0.05)
    kind = type(m).__name__
    cap('file-monitor', 'OK' if seen and 'Poll' not in kind else 'BROKEN', kind + (' no event' if not seen else ''))
except Exception as e:
    cap('file-monitor', 'BROKEN', repr(e)[:120])
try:
    open('/proc/sys/fs/inotify/max_user_watches').read(); cap('inotify-limits', 'OK')
except Exception as e:
    cap('inotify-limits', 'BROKEN', type(e).__name__)
n = Gio.NetworkMonitor.get_default()
cap('network-monitor', 'OK' if n.get_network_available() else 'BROKEN', type(n).__name__)
for scheme, what in (('x-scheme-handler/https', 'default-browser'), ('inode/directory', 'default-file-manager'), ('text/plain', 'default-text-editor')):
    a = Gio.AppInfo.get_default_for_type(scheme, False)
    cap(what, 'OK' if a else 'MISSING', a.get_id() if a else scheme)
s = Gio.Settings.new('org.gnome.desktop.interface') if 'org.gnome.desktop.interface' in Gio.Settings.list_schemas() else None
cap('gsettings-interface', 'OK' if s else 'MISSING', s.get_string('color-scheme') if s else '')
PY
[ -n "${PULSE_SERVER:-}${XDG_RUNTIME_DIR:+x}" ] && { [ -S "${PULSE_SERVER#unix:}" ] || [ -S "$XDG_RUNTIME_DIR/pulse/native" ]; } \
  && cap audio-pulse OK "${PULSE_SERVER:-$XDG_RUNTIME_DIR/pulse/native}" || cap audio-pulse MISSING "no pulse socket"
[ -n "${DISPLAY:-}" ] && cap x11-display OK "$DISPLAY" || cap x11-display MISSING "DISPLAY unset"
n=$(fc-list 2>/dev/null | wc -l); [ "$n" -gt 20 ] && cap fonts OK "$n" || cap fonts BROKEN "$n fonts"
case "${LANG:-}" in ""|C|C.UTF-8|POSIX) cap locale-lang BROKEN "LANG=${LANG:-unset}";; *) cap locale-lang OK "$LANG";; esac
EOF

# Ship the probe as a file (quoting it through adb shell mangles it).
PKG=org.lodos.app
printf '%s\n' "$PROBE" > build/lodos-audit-probe.sh
adb push build/lodos-audit-probe.sh /data/local/tmp/lodos/lodos-audit-probe.sh >/dev/null
adb shell "chmod 644 /data/local/tmp/lodos/lodos-audit-probe.sh; run-as $PKG cp /data/local/tmp/lodos/lodos-audit-probe.sh files/rootfs/home/lodos/.cache/lodos-audit-probe.sh"
GT=300 app_guest "E=\$(tr '\\0' '\\n' < /proc/\$(pgrep -x phosh)/environ | grep -v '^_=' | tr '\\n' ' ')
env \$E WHERE=guest bash /home/lodos/.cache/lodos-audit-probe.sh 2>/dev/null
env \$E timeout 200 flatpak run --env=WHERE=flatpak --command=bash $PROBE_APP /home/lodos/.cache/lodos-audit-probe.sh 2>/dev/null \\
  || echo 'CAP flatpak sandbox BROKEN flatpak run $PROBE_APP failed'
rm -f /home/lodos/.cache/lodos-audit-probe.sh" | tr -d '\r' | grep '^CAP ' | tee build/phone-desktop-audit.txt
adb shell rm -f /data/local/tmp/lodos/lodos-audit-probe.sh; rm -f build/lodos-audit-probe.sh
awk '{c[$4]++} END {printf "AUDIT_SUMMARY ok=%d missing=%d broken=%d\n", c["OK"], c["MISSING"], c["BROKEN"]}' build/phone-desktop-audit.txt
