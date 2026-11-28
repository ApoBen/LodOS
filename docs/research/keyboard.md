# Keyboard notes

## T147 squeekboard PC

The PC nested Phosh `osk` mode enables `screen-keyboard-enabled` and configures
US and Turkish XKB input sources in the guest's dconf session. It starts
squeekboard and opens gnome-text-editor to capture the keyboard after text
focus, then selects Turkish and captures a second frame. Chromium may need
`--enable-wayland-ime --ozone-platform=wayland` for Wayland text input methods.

The PC result is measured by the acceptance run; phone verification remains
pending.
