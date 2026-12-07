#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
! grep -nE '"(org\.gnome\.Calculator|org\.gnome\.clocks|foot)"' android/app/src/main/java/org/lodos/app/session/GuestSessionService.kt || { echo "still in favorites"; exit 1; }
d=$(adb shell "run-as org.lodos.app ls files/rootfs/usr/share/applications" 2>&1) || { echo "phone not reachable"; exit 1; }
for a in org.gnome.Epiphany org.gnome.Calculator org.gnome.clocks foot; do ! grep -q "^$a.desktop" <<<"$d" || { echo "$a still installed"; exit 1; }; done
for a in org.gnome.Nautilus org.gnome.Console org.gnome.TextEditor org.lodos.GameCenter; do grep -q "^$a.desktop" <<<"$d" || { echo "$a missing"; exit 1; }; done
[ -s docs/screens/T456-grid.png ] || { echo "no grid screenshot"; exit 1; }
echo PASS
