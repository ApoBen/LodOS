# Game mode backend (T314)

Goal: `org.lodos.app.game.LAUNCH` (extras `exe` guest abs path, `args` String[], `name`) starts the game so its window goes straight to `lodos-wl` (no phoc/phosh), zero-copy where possible (T289), gamescope optional. The launcher UI is built separately (`docs/game-launcher/ai.md`); this doc is the backend design only. Research only: no code or device touched.

## Reuse

Licenses: `gh api` checked 2026-12-02 for the repos marked (gh); local clones in `third_party/src/` for (local). LodOS is GPL-3.0-or-later.

| Project | What we take | License | GPL-3 compat |
|---|---|---|---|
| Winlator `brunodev85/winlator` (local+gh, `30aafbd`) | **Idea only**: game window reaches Android without a desktop because the app owns the display server (in-app Java X server rendered into a GL surface) and Wine runs `wine explorer /desktop=<name>,<WxH> <exe>` (`XServerDisplayActivity.java:510`). The game window is one window of that X server. Equivalent for us: `lodos-wl` is the display server, the game is its only client. | LGPL-2.1 | yes (LGPL -> GPL). Copy no code unless needed; if so record in THIRD_PARTY.md. |
| GameNative `utkarshdalal/GameNative` (local, `beb443b`) | Launch flow + boot-wait logic: wait for the game's top-level window and ignore `explorer.exe` (`MainViewModel.kt` ~L1096-1139), `renderer.setUnviewableWMClasses("explorer.exe")` (`XServerScreen.kt`). Container/env per game, FEX/box64 presets, steam/gog/epic store glue (later). | GPL-3.0 | yes |
| Lutris `lutris/lutris` (gh) | Data model only: installer YAML scripts (`game:` / `wine:` / `system:` sections), runner + env per game, "prelaunch/postexit" commands. We keep our `GameProfile` JSON but borrow field names/ideas (prefix, env, pre/post commands). Python+GTK, not usable on Android. | GPL-3.0 | yes (idea or code) |
| Heroic `Heroic-Games-Launcher/HeroicGamesLauncher` (gh) | Store account UX reference only (Electron). | GPL-3.0 | yes |
| legendary `derrod/legendary` (gh) | Epic Games CLI (auth, list, download, launch args). Python, runs in the guest: candidate store backend for a later "install" phase, called by the launcher through the guest, not by the LAUNCH path. | GPL-3.0 | yes |
| heroic-gogdl `Heroic-Games-Launcher/heroic-gogdl` (gh) | GOG downloader CLI, same role as legendary. | GPL-3.0 | yes |
| gamescope `ValveSoftware/gamescope` (gh, master `4d55a3a0`) | Optional nested micro-compositor: FSR/NIS upscale, fps limit, embedded Xwayland + WM, `--backend wayland` (nested). Spike only, see "Present path". | BSD-2-Clause (`LICENSE` content checked; GitHub says NOASSERTION because of bundled parts) | yes (BSD-2 permissive). Check bundled submodules before vendoring. |
| cage `cage-kiosk/cage` (gh) | Single-app kiosk compositor on wlroots. Fallback when a game needs a real compositor (rootless Xwayland, WM-dependent launchers) but we still want no phosh. Runs nested exactly like phoc does now (`WLR_BACKENDS=wayland` + patched wlroots in `/opt/wlr-lodos`, T096). | MIT | yes |
| termux-x11 (local, `24ce207`) / tawc (local, `a49a4075`) | Alternative display servers (Lorie X server / Smithay compositor). Already evaluated in `zero-copy-display.md`, `reuse-2026-11.md`; not needed for game mode because `lodos-wl` already is our Smithay compositor. | GPL-3.0 / GPL-3.0+MIT parts | yes |

Takeaways: nothing here replaces the backend. Winlator/GameNative confirm the architecture (display server in the app, game is its only client, wait for the game window, ignore the desktop shell). The only new third-party runtime candidates are optional (gamescope spike, cage fallback).

## Present path

### What exists
- `native/lodos-wl` (Smithay, 1861 lines `lib.rs`): globals `wl_compositor`, `wl_subcompositor`, `wl_shm`, `xdg_wm_base`, `xdg_decoration`, `wl_seat` (pointer/touch/keyboard), `wl_output` + xdg-output, `zwp_linux_dmabuf_v1` with default feedback (lib.rs ~L905, L1109). Every toplevel is forced fullscreen/maximized (`new_toplevel`, L926), which is already what a game wants. Android backend copies SHM or imports AHB (`ahb_*.rs`, `ahb-import` feature).
- `DesktopLaunchPlan` (session package): `EnsureRunDir` -> `StartDisplayActivity("session")` -> wait for `files/display/wayland-0` -> `StartGuest`. Guest sees it as `/run/lodos-host/wayland-0` and the AHB socket as `/run/lodos-host/ahb-wsi.sock` (`LODOS_AHB_WSI_SOCK`).
- Present today is game -> phoc (nested wlroots, `native/wlr-ahb` patch) -> `lodos-wl`. T289 zero-copy: phoc sends AHBs over the AHB-WSI socket, `lodos-wl` hands them to SurfaceFlinger (`phone-zero-copy.md`; measured gain recorded there). The game itself is not part of the zero-copy chain, phoc does the composition.

### Proposed paths

| Path | Chain | When |
|---|---|---|
| **P0 direct (default)** | game Wayland client (native, SDL, Wine `winewayland.drv`, DXVK Wayland WSI) -> `lodos-wl` | everything that can speak Wayland |
| P1 direct + rootful Xwayland | game (X11, Wine `winex11.drv`) -> `Xwayland :N -fullscreen -geometry WxH` (rootful, one Wayland toplevel) -> `lodos-wl` | X11-only games |
| P2 gamescope nested | game -> gamescope (`--backend wayland`, own Xwayland+WM, FSR/NIS/fps limit) -> `lodos-wl` | spike only, off by default |
| P3 cage kiosk | game -> cage (wlroots wayland backend) -> `lodos-wl` | fallback for games that need a WM/rootless Xwayland |

Why rootful Xwayland for P1: it needs no X window manager and no `xwayland-shell-v1` (rootless mode needs the compositor to implement that protocol and map X windows; `lodos-wl` does not, and it should not grow it). Rootful `Xwayland` is a plain `xdg_toplevel` client of `lodos-wl`. Debian `xwayland` is already in the guest package set (`scripts/pc-guest.sh`, T065 proved Xwayland under phoc on PC). Xwayland is X.Org MIT.

### Protocols the direct path needs and `lodos-wl` lacks
`grep` of `native/lodos-wl/src/lib.rs` shows only the globals listed above. Missing, all available as Smithay `delegate_*` helpers:
- `wp_viewporter`: gamescope hard-requires it; Wine/SDL use it for scaling. Needed for resolution scaling without a copy (render at 720p, present at native).
- `zwp_relative_pointer_manager_v1` + `zwp_pointer_constraints_v1`: mouse look / touch-as-mouse in games (Wine and SDL request them; gamescope uses them).
- `wp_presentation` (presentation-time): frame pacing feedback; gamescope uses it; DXVK/Wine optional.
- `wp_fractional_scale_v1`, `wp_single_pixel_buffer_v1`: optional, skip for v1.
- `zwp_linux_dmabuf_v1` is present, but whether `lodos-wl` can *import* a client dma-buf and turn it into an AHB (instead of failing / copying) is not verified here. See `ahb-dmabuf.md`, `guest-dmabuf-import.md`, `mali-ahb-import.md` before assuming. If it cannot, the game client must present through the AHB-WSI path (Vulkan layer `native/vk-bridge`/`wlr-ahb` style, `LODOS_AHB_WSI_SOCK` is already exported to the guest) instead of Wayland dmabuf.

### Zero-copy for a direct game
Two candidates, to be decided by the task list (task 9):
1. Game Vulkan swapchain over Wayland WSI -> `zwp_linux_dmabuf_v1` -> `lodos-wl` imports dma-buf -> AHB -> ASurfaceTransaction (no phoc, removes one full-frame composition compared to today).
2. Game Vulkan layer pushes AHB frames to `ahb-wsi.sock` (same wire protocol as `ahb_proto.rs`, used by `wlr-ahb` today); `lodos-wl` is unchanged. This is the same layer that can host lodos-fg (FSR/frame gen), so FSR happens in-game: gamescope is not required for scaling.
Fallback is the wl_shm copy path (numbers in `phone-zero-copy.md`).

### FPS cap / thermal hooks (already exist, reuse)
- `GameProfileEnv.toEnv`: `DXVK_FRAME_RATE`, `MANGOHUD_CONFIG fps_limit`, `LODOS_FG*`, `LODOS_FG_FPS_CAP`, `LODOS_THERMAL_AUTO`, `LODOS_FPS_AUTO` + `LODOS_FG_FPS_FILE=/run/lodos/fps_target`.
- `FpsAutoController` + `ThermalFpsGovernor` + `AndroidThermalSource`: host service writes `files/run/fps_target` when env has `LODOS_FPS_AUTO=1` (currently wired only inside `GuestSessionService.runDesktop`, L261). The game path must call the same code, so move it into a small shared helper rather than copy it.
- To add: `Surface.setFrameRate()` / preferred display mode on the host `SurfaceView` so the panel refresh matches the cap (cheap, display side).
- gamescope would give `--fps-limit`, not needed (DXVK + lodos-fg already do it).

## LAUNCH backend

### What exists (and what does not)
| Piece | State |
|---|---|
| `game/GameLaunch.resolve(exe, args, profiles, globalSettingsEnv, compatPresets, explicitOverrides, vulkanOk)` -> `GameLaunchPlan(command, env)` with `applyTo(GuestSpec)` | exists, pure, **no caller** |
| `GameProfileStore.match`, `GameProfileEnv`, `CompatPresets`, `WinePrefixPlan.prelude` | exist |
| `GuestLaunch.guestEnv/buildArgv(GuestSpec)` (proot args, binds, GPU plan) | exists; `lodosInit=false` runs `spec.cmd` directly as the guest command |
| `GuestSessionService` (foreground service, `SessionController`, log rotation, `FpsAutoController`, `AudioBridge`, notification Stop) | exists, but it only knows the desktop plan (`ACTION_START` -> `buildPlan` -> phosh target) |
| `DisplayActivity` (hosts `lodos-wl`, input, `client=session`) | exists; Back is swallowed and toggles the phosh overview (`dispatchKeyEvent`, L337) |
| `WineLauncherActivity` | legacy debug (runs a `cmd` extra in the app process, no session, no display). **Do not reuse**; ignore it. |
| Activity/intent-filter for `org.lodos.app.game.LAUNCH`, manifest entry | **missing** |
| Game plan in `DesktopLaunchPlan` (no phoc/phosh), guest units for a game session | **missing** |
| `lodos-wl` kiosk behaviour + missing protocols | **missing** (see above) |

### Components
1. `game/GameLaunchActivity` (`exported=false`, `launchMode=singleTask`, `intent-filter` action `org.lodos.app.game.LAUNCH` + `DEFAULT`; the launcher uses `setPackage`, so non-exported is enough). Thin: parse -> validate -> hand off -> become the game window host.
2. `game/GameLaunchRequest` (pure): `exe` must be non-empty and start with `/`, no NUL; `args` null -> empty; `name` null -> exe basename. Reject otherwise and finish with a toast + `Log.w`. Unit-testable.
3. `GuestSessionService.ACTION_START_GAME` with extras `exe`, `args`, `name`, plus `GuestSessionService.startGame(ctx, request)`. It builds a **game plan** next to `buildPlan`:
   - `DesktopLaunchPlan.createGame(...)` = same steps as the desktop (`InstallSystemdShim`, `EnsureRunDir`, `WaitForSocket`, `StartGuest`) with `StartDisplayActivity` pointing at `GameLaunchActivity` and a `GuestSpec` whose init target is `lodos-game.target` instead of `lodos-phosh.target`. No phoc, no phosh, no `configureUnlockedPhosh`.
   - Inputs for `GameLaunch.resolve`: `GameProfileStore(filesDir)`, `globalSettingsEnv` from `SettingsEnv.toEnv(...)` filtered like `buildPlan` does, `CompatPresets` (same loader as `GameProfilesActivity`), `vulkanOk` from `AndroidDeviceFacts` (same GPU decision as `LODOS_GPU_DRIVER`), `explicitOverrides` = display facts (`WAYLAND_DISPLAY`, `SDL_VIDEODRIVER=wayland`, `WINE...` per P0/P1, `LODOS_AHB_WSI_SOCK` stays from the plan).
   - The plan from `resolve` is handed to the guest through files, not argv: write `files/run/game.json` (`command`, `env`, `name`) and an env file; the init unit reads them. Avoids a second round of quoting on top of `GameLaunch`'s own `shellQuote`.
4. Guest side (init target, not phoc): `lodos-game.target` = `lodos-sessbus` (private session bus, needed by `DBUS_SESSION_BUS_ADDRESS`) + audio/pulse units that already exist for the desktop + `lodos-game.service` (runs `/usr/local/bin/lodos-game-run`, reads `game.json`, exports env, `exec`s the command; for P1 starts rootful Xwayland first and sets `DISPLAY`). `Restart=no`; when the service ends the target ends and `lodos-init` exits with the game's exit code (**verify** `lodos-init` can stop on a specific unit exit and propagate rc; if not, small change in `native/lodos-init`). Simplest alternative if that is awkward: `GuestSpec(lodosInit=false, cmd=[lodos-game-run])` via `GameLaunchPlan.applyTo(spec)` (what `applyTo` was written for), with the wrapper starting dbus + pulse itself. Plan: phase 1 uses the init target (consistent with desktop session handling, lifecycle for free), keep `applyTo` path as fallback.
5. Display: `GameLaunchActivity` reuses the `DisplayActivity` host (either by subclassing / extracting the native-server host into a base class, or by starting `DisplayActivity` with `client=session`, `mode=game`). Game mode differences: immersive sticky, keep screen on, sensor-landscape default, no OSK auto-show, no phosh gesture.
6. Concurrency: only one guest at a time. If the desktop session is running, `ACTION_START_GAME` stops it first (`controller.stop()`) after the user confirms (dialog in `GameLaunchActivity`); reverse is symmetric. "Game inside a running desktop" is out of scope.

### Lifecycle
- **Start**: launcher `startActivity(LAUNCH)` -> `GameLaunchActivity` validates -> `startGame` (foreground service + notification "Game: <name>", Stop action as today) -> display socket up -> guest start. Splash with game name and a spinner until the first `lodos-wl` toplevel is mapped (use the existing ctl `toplevels` count, T050; compare GameNative waiting for the game window and ignoring `explorer.exe`). Timeout (60 s) -> error screen with log tail.
- **Back**: single Back is not forwarded to Android and does not leave the game; it is sent to the game as Escape only if profile asks (default: ignored). Back held 1 s, or double Back within 1 s, or gamepad Start+Select shows a native dialog: Resume / Quit game / Quit and show log. Quit = `controller.stop()` (SIGTERM to the guest tree via `lodos-init --stop-timeout-ms=3000`, same as desktop).
- **Exit (rc=0)**: service stops the session, `GameLaunchActivity.finish()`; same task as the launcher so Android returns to the launcher. Updates `lastPlayed` is the launcher's job (it knows when it started the Activity); backend only returns `RESULT_OK` via `startActivityForResult`-compatible result intent (`exit_code`, `duration_ms`) for optional use.
- **Crash (rc!=0 or signal, or guest start failure)**: `SessionController.fail(...)` state -> `GameLaunchActivity` shows error screen: exit code, last 50 lines (`bugreport.GuestLogTail`), buttons Retry / Share bug report / Back to launcher. No auto restart.
- **App backgrounded**: the foreground service keeps the guest; on return, `lodos-wl` surface is re-created (DisplayActivity already handles surface loss for the desktop). Optional later: SIGSTOP the game tree while in background (battery). Not v1.
- **Process death**: service `onDestroy` already stops the guest (`GuestSessionService.onDestroy`).
- **Logs**: `files/logs/game-<ts>.log` through `LogRotator` (keep 5, same as `guest-<ts>.log`), plus `files/logs/game-launch.log` snapshot of resolved command/env (same idea as `desktop-launch.log`, `GuestLogTail.launchSnapshot`). `lodos-wl` and Xwayland logs go to the existing log dir. The command is logged because the UI contract asks for it before the backend exists; the env is logged with `LODOS_*`/`WINE*`/`DXVK*` only (no home paths).
- **Intent not resolvable** is the launcher's problem (it already shows "not ready"); once the manifest entry exists it resolves.

## Risks

| Risk | Impact | Mitigation |
|---|---|---|
| `lodos-wl` cannot import client dma-buf on Mali/Adreno (unverified here) | direct path copies via wl_shm (slower, see `phone-zero-copy.md`) | decide in task 9: AHB-WSI layer path; keep SHM fallback |
| Missing viewporter/relative-pointer/constraints/presentation breaks Wine/SDL input or scaling | games unusable with mouse look | task 1 first, it is small (Smithay delegates) |
| Wine `winewayland.drv` maturity on box64 + PanVK; DXVK Wayland WSI | black window or no input | P1 (rootful Xwayland + winex11) as fallback, cage as second fallback |
| gamescope needs Vulkan features PanVK-kbase/Turnip-android may lack (DRM modifiers, `VK_EXT_physical_device_drm`, dma-buf import) and its own seat/DRM assumptions | does not start on phone | spike on PC first (task 11), default off; scaling already covered by lodos-fg |
| `lodos-init` cannot end the session on a unit exit / propagate rc | stuck black screen after game exit | task 5 verifies; fallback `lodosInit=false` + `applyTo` |
| Two sessions (desktop + game) fight over `files/display/wayland-0` and `/run/lodos` | crash/garbage | single-guest rule + confirm dialog |
| Back/Home handling: Android may kill the activity while the guest runs | zombie guest | foreground service owns the guest; activity only hosts display; `onDestroy` of service stops it |
| Thermal throttling during long games | fps collapse | reuse `FpsAutoController`, add `setFrameRate` |
| Shell quoting of exe/args | injection into `bash -lc` | `GameLaunch` already quotes each arg; request validation (abs path, no NUL); pass plan through files |
| Third-party code use | license | all candidates GPL/LGPL/MIT/BSD-2; record in THIRD_PARTY.md if code is copied; clones in `third_party/src/` |
| Store CLIs (legendary/gogdl) credentials | privacy | out of scope for LAUNCH; later, keep tokens in app private dir |

## Tasks

Order: PC first (1-6), then Android code (7-9), then phone (10), then optional spikes (11-13). Each task is small; accept idea is an `orch/accept` script check.

1. `lodos-wl`: add `wp_viewporter`, `zwp_relative_pointer_manager_v1`, `zwp_pointer_constraints_v1`, `wp_presentation` globals via Smithay delegates; env `LODOS_WL_KIOSK=1` keeps one fullscreen toplevel and focuses the newest. Accept (PC): `cargo test --features headless` passes; a headless test client lists the new globals (`wayland-info` or an existing test client under `native/lodos-wl/tests`).
2. PC direct run: `scripts/pc-game.sh run <cmd...>` starts headless `lodos-wl` (no phoc/phosh/lodos-init), runs a Wayland client (e.g. `weston-simple-shm`/glmark2-wayland from the guest) as the game, dumps a PNG through the ctl socket. Accept: `toplevels` count = 1, PNG not black, no phoc process in the tree.
3. PC Wine P0/P1: same script runs a Windows test exe (notepad or a small d3d sample) first with `winewayland.drv` direct, then rootful `Xwayland -fullscreen` + `winex11.drv` (script option `--x11`). Accept: PNG non-black for at least the Xwayland variant (`xterm` first, wine second); document which variant works in `docs/research/`.
4. `GameLaunchRequest` (pure Kotlin) + unit tests: relative exe, empty exe, NUL, null args, missing name. Accept: `./gradlew testDebugUnitTest --tests '*GameLaunchRequest*'` (or the project's existing unit test command) passes.
5. Guest units + wrapper: `lodos-game.target`, `lodos-game.service`, `lodos-game-run` (reads `game.json`, exports env, optional rootful Xwayland, `exec`s command) under `scripts/guest/` and installed by the rootfs builder; verify `lodos-init` stops on unit exit and returns its rc (patch `native/lodos-init` if needed, with `patches/` rules if upstream code). Accept (PC): `scripts/pc-game.sh init-run /bin/true` exits 0, `... /bin/false` exits non-zero, `/run/lodos` clean afterwards.
6. `DesktopLaunchPlan.createGame` + `GameSessionPlan` (pure): steps, init target `lodos-game.target`, no phoc env, binds, game.json content derived from `GameLaunch.resolve`. Accept: JVM unit tests assert no `lodos-phosh.target`, `WAYLAND_DISPLAY` = host socket, exe/args round-trip with quotes and spaces.
7. Android: `GameLaunchActivity` + manifest (`exported=false`, intent-filter) + `GuestSessionService.ACTION_START_GAME`/`startGame`, shared `FpsAutoController` helper moved out of `runDesktop`, single-guest rule and confirm dialog. Accept: `./gradlew assembleDebug` builds; unit test asserts `PackageManager`-free intent parsing; `aapt dump xmltree` (or manifest merge output) contains the action.
8. Lifecycle/UI: back-hold/double-back dialog, exit result, crash screen with log tail, `game-<ts>.log` rotation + `game-launch.log`. Accept: pure `GameExit` classifier unit tests (rc 0, rc!=0, signal, start failure -> UI state), log rotation test reusing `LogRotator`.
9. Zero-copy decision + implementation for direct games: verify dma-buf import in `lodos-wl` on the PC headless backend with the AHB mock (`native/lodos-wl/src/bin/ahb_mock_server.rs`, `ahb-e2e-test.sh`); if import is not possible implement the AHB-WSI Vulkan layer route (reuse `vk-bridge`/`wlr-ahb`). Accept (PC): ahb e2e script shows N frames delivered to the mock with a game client and no phoc; copy path still works with `LODOS_ZERO_COPY=0`.
10. Phone smoke (needs_phone): `adb shell am start -n org.lodos.app/.game.GameLaunchActivity -a org.lodos.app.game.LAUNCH --es exe /sdcard/Games/<x> --es name <x>` for one native Linux game and one `.exe` (Hades path from `docs/research/hades-path.md`). Accept: screenshot of the game, `logcat` shows session start/stop, Back-hold quits, `ps` shows no phoc/phosh, FPS number recorded against the phoc path.
11. (optional, PC) gamescope spike: build or install gamescope in the PC guest, run `gamescope --backend wayland -W .. -H .. -- <client>` nested on headless `lodos-wl` after task 1; record needed protocols/Vulkan features and whether it starts on PanVK/Turnip. Accept: `docs/research/gamescope-spike.md` with PASS/FAIL and exact errors; default stays P0.
12. (optional) cage fallback: package `cage` in the guest (MIT, wlroots from `/opt/wlr-lodos`), script option `--kiosk`. Accept (PC): same PNG check as task 2 through cage.
13. Docs hand-off: add a short "backend ready" note to `docs/game-launcher/ai.md` section 4 (Intent resolves, result extras, logs location) after task 7 so the launcher UI author can drop the "not ready" fallback. Accept: grep for `game-launch.log` and `GameLaunchActivity` in that file.
