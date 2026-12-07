# T438 Krita Phone Usability Notes

Device under test: POCO X7 Pro (`1220x2712`, `520 dpi`, Mali-G720, non-rooted, `tawcroot -i 1000:1000`, `phoc 0.46.0` + `phosh 0.46.0` + `Xwayland 24.1.6`, `krita 5.2.9+dfsg-1+deb13u1`).

## Observations from phone probes

- Krita 5.2.9 rejects Wayland (`Krita does not support the Wayland platform. Use XWayland to run Krita on Wayland. Krita will close now.`) and unconditionally uses X11 (`xcb`).
- Enabling `xwayland=true` in `CompositorIni` (when `/usr/bin/Xwayland` is installed) plus propagating `DISPLAY` from `phoc` into `phosh` and `dbus-update-activation-environment`, and fixing `tawcroot` `SO_PEERCRED` (`patches/tawc/0006-tawcroot-so-peercred-uses-virtual-identity.patch`) allowed `Xwayland :0` to accept both `phoc`'s XWM and Krita.
- Krita launched inside the live `lodos-init` session (`t438-krita.service`), opened `DISPLAY=:0`, and created a `900x1200` RGBA canvas (`Created image "Unnamed", 900 * 1200 pixels`).
- Final run (acceptance `orch/accept/T438.sh`): stroke drawn on canvas (`STROKE_DRAWN=1`, swipe kept inside the canvas area), `KRITA_VER=5.2.9+dfsg-1+deb13u1`, `LAUNCH_MS=7692`. Removed the forced `QT_ENABLE_HIGHDPI_SCALING=0` / `QT_AUTO_SCREEN_SCALE_FACTOR=0` from the launch script.
- UI scale: menu text in `docs/screens/T438-krita.png` is about 27 px tall; 3 mm at 520 dpi is about 61 px. Result `UI_SCALE_OK=0`: menus and toolbar are too small for touch use (see item 8).

## USABILITY

1. **X11/Xwayland apps blocked in Phosh desktop sessions (`xwayland=false` + `SO_PEERCRED` uid mismatch)**
   - **Observed symptom:** X11 apps (including Qt5/Krita) cannot start under Phosh without Xwayland, and under `tawcroot -i 1000:1000` `SO_PEERCRED` returned `uid=0` while `Xwayland` checked `getuid() == 1000`, failing with `Authorization required, but no authorization protocol specified`.
   - **Generic fix layer:** Enable `[core] xwayland=true` in `CompositorIni.kt` when `/usr/bin/Xwayland` exists, propagate `DISPLAY` before `dbus-update-activation-environment --all` in `GuestSessionService.kt`, and rewrite `SO_PEERCRED` to the guest virtual identity (`tawcroot` patch `0006`).

2. **`XDG_RUNTIME_DIR` (`/run/lodos`) permissions (`0777` instead of `0700`)**
   - **Observed symptom:** `dbus` failed creating its transient service directory and Qt `QStandardPaths` rejected/warned on world-writable `/run/lodos`.
   - **Generic fix layer:** Keep `files/run` `0700` owner-only in `GuestSessionService.kt` and `AudioBridge.kt`.

3. **Wayland-only `/opt/mesa-lodos/lib` breaking X11/GLX applications**
   - **Observed symptom:** `/opt/mesa-lodos/lib` is built with `-Dplatforms=wayland -Dglx=disabled`. Inheriting `LD_LIBRARY_PATH=/opt/mesa-lodos/lib:...` and `LIBGL_DRIVERS_PATH=/opt/mesa-lodos/lib` from the desktop session caused Krita (X11/GLX) to `SIGSEGV` in 288 ms; unsetting them allowed Krita to start and open the canvas.
   - **Generic fix layer:** Scope Wayland-only `/opt/mesa-lodos/lib`, `/opt/wlr-lodos/lib`, and `EGL_PLATFORM=wayland` to `lodos-phoc.service` / Wayland clients instead of exporting them to X11 clients, or build `/opt/mesa-lodos` with X11/GLX support.

4. **Desktop windows and dialogs wider than portrait phone logical width (`406x904` at `scale=3`)**
   - **Observed symptom:** In `build/t438/probe6.png`, Krita's startup warning dialog extended past the right screen edge when `sm.puri.phoc scale-to-fit` was `false`. Meanwhile `Xwayland` already reports `406x904` logical pixels (`Scale: 1, Logical DPI: 96`) upscaled `3x` by `phoc`.
   - **Generic fix layer:** Enable `gsettings set sm.puri.phoc scale-to-fit true` in `GuestSessionService.kt` so oversized Wayland/Xwayland windows and dialogs scale down to fit the phone display, and avoid stacking `QT_SCALE_FACTOR` on top of `phoc scale=3`.

5. **Qt `QStorageInfo` sees `/proc/mounts` Android `erofs ro` root (`/`) as read-only / 0 bytes free**
   - **Observed symptom:** Krita logged `kf.config.core: Couldn't write "/home/lodos/.config/kritarc" . Disk full?` and `no writable location for a swap file found` even though `308 GB` were free on `/data` and `open`/`replace` on `/home/lodos/.config` succeeded.
   - **Generic fix layer:** Shadow `/proc/mounts` and `/proc/self/mountinfo` in `tawcroot` / `proot` so `/` reports as a writable rw filesystem with guest rootfs space.

6. **No right-click / hover from finger touch**
   - **Observed symptom:** Desktop toolbars, canvas context menus, and color/layer popovers expect secondary mouse click and pointer hover, whereas phone finger touch only emits `wl_touch`.
   - **Generic fix layer:** Synthesize long-press -> pointer secondary button (`BTN_RIGHT`) and optional touch-to-pointer fallback in `DisplayActivity` / `lodos-wl` (`TouchMapper` + `ControlMsg`), while keeping stylus tools on `zwp_tablet_v2` (`T437`).

7. **Missing keyboard shortcuts and modal/text input on phone**
   - **Observed symptom:** Desktop workflows rely on `Ctrl+N`, `Ctrl+Z`, `Esc`, `Enter`, and numeric/text entry inside dialogs without a hardware keyboard.
   - **Generic fix layer:** Session-wide OSK (`squeekboard` or Android IME bridge `lodos-ime`) plus a generic `DisplayActivity` modifier/shortcut overlay bar (`Ctrl`, `Alt`, `Esc`, `Tab`, `Enter`).

8. **Krita menus and toolbar too small on the 520 dpi phone (`UI_SCALE_OK=0`)**
   - **Observed symptom:** menu text about 1.3 mm tall, toolbar icons and Layers/Color panels cramped; the right-hand panels are cut off at the screen edge.
   - **Generic fix layer:** set one Qt/GTK scale factor for all X11 and Wayland clients in the Phosh session env (`GuestSessionService.kt`), derived from the physical DPI, not per-app; keep `phoc scale-to-fit` as in item 4.

9. **Qt `QSaveFile`/`QFile::copy` fail in the guest ("Couldn't write kritarc. Disk full?"), so Krita never self-installs default bundles**
   - **Observed symptom:** no brush presets, modal "You don't have any resource bundles enabled" dialog on startup that swallows all touch input (swipe changed no pixels, `STROKE_DRAWN=0`); `kritarc` is never saved. Disk is not full (308 GB free).
   - **Generic fix layer:** tawcroot/guest syscall layer (find the failing syscall behind Qt's atomic temp-file+rename write; plain `cp`/`mv` work). Workaround in `phone-krita.sh`: seed `~/.local/share/krita/bundles` with plain `cp`.
