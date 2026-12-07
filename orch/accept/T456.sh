#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
! grep -nE '"(org\.gnome\.Calculator|org\.gnome\.clocks|foot|org\.gnome\.TextEditor)"' android/app/src/main/java/org/lodos/app/session/GuestSessionService.kt || { echo "still in favorites"; exit 1; }
d=$(adb shell "run-as org.lodos.app ls files/rootfs/usr/share/applications" 2>&1) || { echo "phone not reachable"; exit 1; }
for a in org.gnome.Epiphany org.gnome.Calculator org.gnome.clocks foot org.gnome.TextEditor org.gtk.Demo4 org.gtk.WidgetFactory4; do ! grep -q "^$a.desktop" <<<"$d" || { echo "$a still installed"; exit 1; }; done
for a in org.gnome.Nautilus org.gnome.Console org.gnome.Settings org.lodos.GameCenter org.xfce.mousepad io.github.celluloid_player.Celluloid org.gnome.Loupe org.gnome.Papers org.gnome.FileRoller; do grep -q "^$a.desktop" <<<"$d" || { echo "$a missing"; exit 1; }; done
e=$(adb shell "run-as org.lodos.app readlink files/rootfs/etc/alternatives/editor" 2>/dev/null); [[ "$e" == *micro* ]] || { echo "default editor not micro: $e"; exit 1; }
[ -s docs/screens/T456-grid.png ] || { echo "no grid screenshot"; exit 1; }
echo PASS
