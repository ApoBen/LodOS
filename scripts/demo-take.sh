#!/bin/bash
# One continuous desktop take for the promo (user 12-11): Console+fastfetch -> overview -> Bazaar (scroll) -> overview -> KiCad (LodOS board, zoom/pan).
# Transitions are real Phosh overview animations (user: "son uygulamalara geçiş ve oradan sonraki sahneye").
# usage: ANDROID_SERIAL=... scripts/demo-take.sh <out.mp4>   (guest commands via /tmp/claude-1000/g.sh; records via lodos-screenrecord.sh only)
set -u; out=${1:?out.mp4}; G=/tmp/claude-1000/g.sh
g() { GT=60 bash "$G" "$1"; }
waitwin() { g "for i in \$(seq 40); do pgrep -f '$1' >/dev/null && break; sleep 0.25; done; sleep ${2:-3}"; }
overview() { g "wtype -k Super_L"; sleep 1.6; }
g 'gsettings set org.gnome.desktop.a11y.applications screen-keyboard-enabled false; pkill -x squeekboard; pkill -x kgx; pkill -f bazaar; pkill -f pcbnew; sleep 1; wtype -k Escape'
bash "$(dirname "$0")/lodos-screenrecord.sh" "$out" 75 & rec=$!
sleep 2
g 'export VK_ICD_FILENAMES=/opt/lodos-gpu/panvk/panfrost_icd.aarch64.json MESA_LOADER_DRIVER_OVERRIDE=zink PANVK_DEBUG=no_crc MESA_VK_IGNORE_CONFORMANCE_WARNING=1; setsid kgx >/dev/null 2>&1 &'; waitwin kgx 3
g 'wtype -M ctrl -k l -m ctrl; sleep 1.2; wtype -d 120 fastfetch; sleep 0.4; wtype -k Return'; sleep 5
overview
g 'setsid flatpak run io.github.kolunmi.Bazaar >/dev/null 2>&1 &'; waitwin bazaar 14
g 'for i in 1 2 3 4; do wtype -k Page_Down; sleep 0.9; done'; sleep 1
overview
g 'setsid flatpak run --command=pcbnew org.kicad.KiCad /app/share/kicad/demos/pic_programmer/pic_programmer.kicad_pcb >/dev/null 2>&1 &'; waitwin pcbnew 16
g 'wtype -k Home; sleep 1.5; for k in F1 F1 F2 F2; do wtype -k $k; sleep 1.5; done'
wait $rec
