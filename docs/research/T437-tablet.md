# Tablet protocol reuse for T437

REPO=native/lodos-wl/src/lib.rs:77 (Smithay tablet manager import)

- `REPO=native/lodos-wl/src/lib.rs:77` uses Smithay `0.7` (`native/lodos-wl/Cargo.toml:23`, exact locked package `smithay 0.7.0` in `native/lodos-wl/Cargo.lock`). Its tablet-manager module provides `TabletManagerState`, `TabletSeatTrait`, tablet/tool descriptors, and pressure/tilt/proximity/tip/button event methods (`~/.cargo/registry/src/*/smithay-0.7.0/src/wayland/tablet_manager/mod.rs:79`; local Cargo registry source, not vendored).
- `REPO=native/lodos-wl/src/lib.rs:1880` previously advertised touch, pointer, keyboard only. Smithay 0.7 exposes the tablet-v2 global and handlers, so the compositor can emit tablet events directly without protocol implementation or third-party patches.
- `REPO=native/lodos-wl/src/lib.rs:1110` routes pointer/touch focus using existing hit testing. lodos-wl is the outer compositor, while phoc/wlroots is the nested guest compositor; client handling depends on the nested wlroots build enabling and relaying `zwp_tablet_manager_v2` tablet events. No wlroots patch is justified until an end-to-end client test shows that relay is missing.
- Tool pressure is normalized `[0,1]` and Smithay scales it to Wayland's 16-bit value; tilt is passed in degrees. Android touch remains on the existing separate `wl_touch` path.
