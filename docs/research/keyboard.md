# Keyboard notes

## T147 squeekboard PC

Measured on PC nested Phosh (`scripts/pc-desktop.sh osk`):
- Guest units set `screen-keyboard-enabled` and XKB sources `[us, tr]` via a
  dconf-backed `lodos-phosh.service` ExecStartPre (only when `LODOS_OSK=1`).
- `lodos-osk.service` runs squeekboard after phosh. `GDK_BACKEND=wayland` is
  required; without it GTK falls back to X11 and fails with
  `Cannot open display:`.
- Tapping the text editor's text area shows the squeekboard panel
  (`docs/screens/T147-osk.png`, bottom-40% pixel diff ~0.85).
- Layout switch: the globe key opens a popover (English (US) / Turkish /
  Emoji / Terminal); tapping Turkish shows the layout with `ı` and `Çğ` keys
  (`docs/screens/T147-osk-tr.png`). Setting the gsettings `current` index alone
  did not change squeekboard's layout.
- Chromium may need `--enable-wayland-ime --ozone-platform=wayland` for
  Wayland text input methods (not tested here).

Phone verification is pending (T110 blocked on lock screen).
