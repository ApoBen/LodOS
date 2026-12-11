#!/bin/bash
# One continuous desktop take for the promo (user 12-11): all apps already open in the background (not Hades),
# scenes change only through the Phosh overview (recent apps): Console+fastfetch -> Bazaar (scroll) -> KiCad ECC83 board (zoom to LodOS logo).
# Every scene moves (typing, scrolling, zooming). Hades is a separate clip, joined in the edit with the "esinti" transition.
# usage: ANDROID_SERIAL=... scripts/demo-take.sh <out.mp4>   (guest commands via /tmp/claude-1000/g.sh; records via lodos-screenrecord.sh only)
set -u; out=${1:?out.mp4}; G=/tmp/claude-1000/g.sh
g() { GT=${GT:-60} bash "$G" "$1"; }
BOARD=/home/lodos/Demo/ecc83-lodos/ecc83-pp_v2.kicad_pcb   # docs/promo/kicad/ecc83-lodos (copied to the phone)
BAZAAR=${BAZAAR:-0}   # T678: Bazaar window does not open yet; splice its clip at an overview frame later
# switch via recents: open overview, raise the target, close overview -> Phosh animates overview -> app
goto() { g "wlrctl pointer move 5000 5000; DISPLAY=:0 xdotool mousemove 5000 5000; wtype -k Super_L; sleep 1.8; wlrctl toplevel focus app_id:$1; sleep 0.4; wtype -k Super_L; sleep 1.2"; }

# --- prep (not recorded): open every app in the background
GT=240 g "wlr-randr --output WL-1 --transform 270; gsettings set org.gnome.desktop.a11y.applications screen-keyboard-enabled false; pkill -x squeekboard; pkill -x kgx; pkill -f bazaar; gsettings set org.gnome.desktop.interface cursor-theme lodos-blank   # no visible pointer in the video (~/.icons/lodos-blank, transparent)
pkill -f pcbnew; for i in \$(seq 30); do pgrep -x pcbnew >/dev/null || break; sleep 0.5; done; sleep 1
# clean canvas: hide the side panels (layer manager, properties)
sed -i -e 's/\"show_layer_manager\": true/\"show_layer_manager\": false/' -e 's/\"show_properties\": true/\"show_properties\": false/' ~/.var/app/org.kicad.KiCad/config/kicad/10.0/pcbnew.json
export VK_ICD_FILENAMES=/opt/lodos-gpu/panvk/panfrost_icd.aarch64.json MESA_LOADER_DRIVER_OVERRIDE=zink PANVK_DEBUG=no_crc MESA_VK_IGNORE_CONFORMANCE_WARNING=1
setsid flatpak run --env=GDK_BACKEND=x11 --env=XCURSOR_THEME=lodos-blank --command=pcbnew org.kicad.KiCad $BOARD   # X11: xdotool wheel/keys work (wtype keys do not reach the Wayland canvas)
 >/dev/null 2>&1 &
[ $BAZAAR = 1 ] && gtk-launch io.github.kolunmi.Bazaar
for i in \$(seq 200); do wlrctl toplevel list | grep -q 'ecc83' && break; sleep 1; done
# X11 pcbnew: click empty canvas (focus, no tooltip), refill the GND pour (b), fit board (ctrl+Home)
export DISPLAY=:0; sleep 8; w=\$(xdotool search --name 'PCB Editor' | head -1); xdotool windowactivate \$w; sleep 1
xdotool mousemove --window \$w 100 330 click 1; sleep 0.5; xdotool key Escape b; sleep 6; xdotool key ctrl+Home; sleep 1
unset DISPLAY; setsid kgx >/tmp/kgx.log 2>&1 &
for i in \$(seq 40); do wlrctl toplevel list | grep -q '^org.gnome.Console' && break; sleep 0.5; done; sleep 3
wtype -M ctrl -k l -m ctrl; wlrctl pointer move 5000 5000; wlrctl toplevel list"

# --- take
bash "$(dirname "$0")/lodos-screenrecord.sh" "$out" 55 & rec=$!
sleep 2.5
g 'wtype -d 120 fastfetch; sleep 0.4; wtype -k Return'; sleep 5
if [ $BAZAAR = 1 ]; then goto io.github.kolunmi.Bazaar
g 'for i in 1 2 3 4; do wtype -k Page_Down; sleep 1.1; done'; sleep 0.5; fi
goto pcbnew
# slow tour with X11 wheel zoom around the pointer: tube close-up, out, LodOS logo close-up, whole board
x() { echo "export DISPLAY=:0; w=\$(xdotool search --name 'PCB Editor' | head -1);"; }
g "$(x) xdotool mousemove --window \$w 100 330 click 1; sleep 0.3; xdotool key ctrl+Home; sleep 1
for i in \$(seq 16); do xdotool mousemove --window \$w \$((100+i*22)) \$((330-i*8)); sleep 0.04; done; sleep 0.3   # glide to the tube (~452,194)
for i in 1 2 3 4; do xdotool click 4; sleep 0.45; done; sleep 2
for i in 1 2 3 4; do xdotool click 5; sleep 0.35; done; sleep 0.4
for i in \$(seq 14); do xdotool mousemove --window \$w \$((452-i)) \$((194+i*6)); sleep 0.04; done; sleep 0.3   # down to the logo (~438,278)
for i in 1 2 3 4; do xdotool click 4; sleep 0.45; done; sleep 2.5
xdotool key ctrl+Home; sleep 0.3; xdotool mousemove 5000 5000; sleep 2.2"
wait $rec
g 'gsettings reset org.gnome.desktop.interface cursor-theme'
