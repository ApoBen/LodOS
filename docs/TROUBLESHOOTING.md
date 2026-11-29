# LodOS Troubleshooting Guide

> [Türkçe Sorun Giderme (TROUBLESHOOTING.tr.md)](TROUBLESHOOTING.tr.md) · [FAQ](FAQ.md) · [Supported Devices](DEVICES.md)

Every entry below maps real failures recorded during LodOS bring-up (`ai.md`,
`docs/research/`) to their root cause, verified fix, and check command.

---

## Display, Compositor & GPU Rendering

### Black screen or blank textures in Zink apps running over `vk-bridge`

- **Cause:** Earlier `vk-bridge` builds swapped `(set, template)` parameters in
  `vkUpdateDescriptorSetWithTemplate` (`R55` / `T150`), causing texture uploads
  to execute while descriptor sampling read `(0, 0, 0, 0)` or `(0, 0, 0, 255)`.
- **Fix:** Update `native/vk-bridge` past commit `T150` and verify batching with
  and without `VKB_NO_BATCH=1`.
- **How to verify:** `bash scripts/selftest.sh` (or inspect `VKB_TRACE` output on
  an active `glesprobe` textured draw case).
- **Evidence:** `ai.md` (`R55`, `T139`, `T150`), `docs/research/T097-zink-texture.md`

### Vertically flipped or black screenshot in `phoc` headless dump

- **Cause:** Older `wlroots` `LODOS_WLR_NODRM` readback dumped bottom-up OpenGL
  rows without Y-inversion (`T164`), or `wlroots` on the tablet was cached from
  before the fix (`T186`).
- **Fix:** Rebuild `wlroots` with the updated `patches/wlroots` series so image
  correlation (`corr`) is upright `1.000`, and clear stale cached `.so` outputs.
- **How to verify:** Run the headless Phoc/PPM dump and check orientation and non-black variance.
- **Evidence:** `ai.md` (`T097`, `T164`, `T186`, `T191`), `patches/wlroots/README.md`, `docs/research/T097.md`

### Nested `phoc` falls back to CPU `pixman` instead of GPU `gles2` / Zink

- **Cause:** Upstream `wlroots` refuses `gles2` / `vulkan` in headless/nested
  mode when the `proot` guest exposes no `/dev/dri` DRM render node (`R25`, `R33`).
  Additionally, surfaceless Zink over KGSL requires `WLR_RENDERER_ALLOW_SOFTWARE=1` (`T186`).
- **Fix:** Apply the `patches/wlroots` `LODOS_WLR_NODRM` patchset, rebuild with
  full ABI (`drm`, `libinput`, `xwayland`), and launch `phoc` with `PHOC_RENDERER=zink`
  and `WLR_RENDERER_ALLOW_SOFTWARE=1` when no hardware DRM node exists.
- **How to verify:** Capture `G_MESSAGES_DEBUG=all` logs from `phoc` and grep for
  `zink` / `gles2` instead of `pixman`.
- **Evidence:** `ai.md` (`R25`, `R33`, `R42`, `T073`, `T096`, `T186`), `docs/research/S2-gpu-desktop.md`

### Phosh stays on the lockscreen or ignores window resize requests

- **Cause:** `phoc` ignores dynamic `request_state` mode changes (`R19`), and
  desktop brings up the Phosh lockscreen ("Slide up to unlock") unless auto-unlock
  is configured (`ai.md` line 332).
- **Fix:** Pin the exact output resolution in `phoc.ini` and launch Phosh with
  `phosh --unlocked` plus `gsettings set org.gnome.desktop.session idle-delay 0`.
  Keep `GSETTINGS_BACKEND` persistent or configure via `lodos-init` units (`R59`).
- **How to verify:** Check `wlctl.py` `toplevels` count and inspect the PPM/PNG dump.
- **Evidence:** `ai.md` (`R19`, `R59`, `T110`), `tools/wlctl.py`, `docs/research/S3-phosh-guest.md`

### Low FPS on Samsung Galaxy Tab S9 Ultra (~200–230 `glmark2` score instead of smooth 60 FPS)

- **Cause:** During background/offscreen GPU runs on the SM8550 tablet, Android's
  `devfreq` governor keeps Adreno `cur_freq` pinned at its minimum `220 MHz` floor
  (`ai.md` line 410). Changing mesa/glmark2 `frame-end` env vars (`T170`) does not
  unlock clock scaling.
- **Fix:** Ensure foreground DisplayActivity / Android `PerformanceHint` (`ADPF`)
  hints are active during game mode (`D8`) and run benchmarks with the screen on
  and thermal throttling idle.
- **How to verify:** Compare baseline vs interactive session logs using
  `python3 -I tools/frame-stats.py --compare baseline.log active.log`.
- **Evidence:** `ai.md` (`D8`, `T162`, `T170`), `docs/research/turnip-tablet.md`, `tools/frame-stats.py`

### Display framerate hits a ~40 FPS ceiling under animations or games

- **Cause:** Current `lodos-wl` guest presentation (`R23`) performs guest readback
  plus CPU `wl_shm` buffer copies into `Framebuffer` / `SurfaceView`.
- **Fix:** Complete the `AHB-WSI` zero-copy pipeline (`native/lodos-wl/src/ahb_server.rs`
  + `native/vk-bridge/icd/ahb_wsi_client.c` + `native/lodos-wl/src/ahb_import.rs`)
  and use `ASurfaceTransaction_setBuffer` game mode for single-toplevel fullscreen apps.
- **How to verify:** Check pacing/jank before and after with `python3 -I tools/frame-stats.py`.
- **Evidence:** `ai.md` (`R3`, `R23`, `T220`), `docs/research/zero-copy-display.md`, `docs/research/surfaceflinger-present.md`

---

## GPU Drivers (`/dev/mali0`, `/dev/kgsl-3d0`, PanVK, Turnip & Zink)

### Guest fails to open `/dev/mali0` or `/dev/kgsl-3d0` (GPU not detected)

- **Cause:** Device node was not bind-mounted into `proot` (`-b /dev/mali0` or
  `/dev/kgsl-3d0`), or OEM SELinux policy restricts `gpu_device` access for a
  particular vendor kernel (`R1`, `R56`).
- **Fix:** Confirm `GuestGpuEnv` binds the device node matching `DeviceClass` /
  GPU family (`scripts/phone-guest-panvk.sh` / Turnip tablet runner) and check
  `ls -l /dev/mali0 /dev/kgsl-3d0`. Fall back to `vk-bridge` (`D30`) if SELinux
  blocks direct guest open.
- **How to verify:** Run `vulkaninfo --summary` inside the guest and check for
  `PanVK-G720` or `Turnip Adreno (TM) 740`.
- **Evidence:** `ai.md` (`D28`, `D30`, `R1`, `R56`, `T145`, `T171`), `docs/research/turnip-tablet.md`

### `vulkaninfo` or OpenGL apps fall back to CPU `llvmpipe` / `swiftshader`

- **Cause:** `VK_ICD_FILENAMES` points to an absent manifest (or user-imported
  PanVK driver in Settings failed ELF checks / got cleared), or Zink overrides
  `MESA_LOADER_DRIVER_OVERRIDE=zink` and `GALLIUM_DRIVER=zink` are unset. On DRM-less
  proot guests, stock upstream Mesa `kopper` also fails without LodOS's patches (`R25`).
- **Fix:** Verify `VK_ICD_FILENAMES` resolves to a valid `aarch64` ICD `.json` and
  `libvulkan_panfrost.so` / `libvulkan_freedreno.so`, export `MESA_LOADER_DRIVER_OVERRIDE=zink`,
  and avoid shipping or installing `lavapipe`/`llvmpipe` (`D22`).
- **How to verify:** Check `glxinfo` / `glesprobe` renderer string shows `zink Vulkan`
  rather than `llvmpipe`.
- **Evidence:** `ai.md` (`D22`, `R25`, `T067`, `T151`, `T171`, `T185`), `patches/mesa/README.md`

### User-imported PanVK driver selection disappears when rotating the screen

- **Cause:** `SettingsActivity` originally held the picked SAF library URI only in
  volatile field state lost across configuration/orientation recreation (`T185`).
- **Fix:** Fixed in `T187`: pending library selection is preserved across
  `onSaveInstanceState`. Ensure an up-to-date APK build is installed.
- **How to verify:** Pick `libvulkan_panfrost.so` in Settings, rotate the device,
  then pick `panfrost_icd.aarch64.json` to complete import.
- **Evidence:** `ai.md` (`T185`, `T187`)

### `vkGetMemoryFdKHR(DMA_BUF)` returns `fd=-1` or PanVK kbase import returns `ENOMEM` on Mali

- **Cause:** The MediaTek Mali vendor driver marks `DMA_BUF` as **import-only**
  (`vkGetMemoryFdKHR` returns `VK_SUCCESS` with `fd = -1`), and MediaTek `gralloc`
  places `anon_inode:gralloc_extra` at `native_handle_t->data[0]` while the real
  `dma-buf` lives at `data[1]` (`R11`, `docs/research/ahb-dmabuf.md`).
- **Fix:** Allocate shareable buffers host-side as `AHardwareBuffer` (`AHARDWAREBUFFER_USAGE_GPU_SAMPLED_IMAGE`),
  probe all `0..numFds` descriptors instead of hardcoding `fd[0]`, and pass the
  true `dmabuf` fd to the guest (`docs/research/guest-dmabuf-import.md`).
- **How to verify:** Run `tools/ahbprobe` on device and inspect `native_handle` indices.
- **Evidence:** `ai.md` (`R11`, `T009`), `docs/research/ahb-dmabuf.md`, `docs/research/guest-dmabuf-import.md`

### DXVK or `vkd3d-proton` refuses to initialize on Mali-G720 (`PanVK`)

- **Cause:** `tools/vk-gap.py` confirms PanVK (`PAN_ARCH == 12`) lacks 6 core
  items DXVK 2.7.1 requires (`textureCompressionBC`, `fillModeNonSolid`,
  `multiViewport`, `shaderClipDistance`, `shaderCullDistance`, and default-on
  `geometryShader`), plus 2 items needed by `vkd3d-proton` (`VK_EXT_transform_feedback`,
  `robustImageAccess2`).
- **Fix:** Target the Adreno/Turnip tablet (`docs/research/hades-path.md`) for
  immediate DXVK runs, or track the compute BCn transcoding and NIR lowering roadmap
  on Mali (`docs/research/panvk-missing-features-plan.md`).
- **How to verify:** `python3 -I tools/vk-gap.py docs/research/panvk-features-g720.json data/vk-requirements/dxvk-2.7.1.json`.
- **Evidence:** `docs/research/panvk-dxvk-gap.md`, `docs/research/panvk-missing-features-plan.md`, `tools/vk-gap.py`

### `vk-bridge` fails or crashes on custom Vulkan layers / ICD magic checks

- **Cause:** Direct `dlopen` ICD loaders expect the first `uintptr_t` of dispatchable
  handles to hold loader magic and invoke `vk_icdGetInstanceProcAddr` (`R12`), while
  layer code calling global `vk*` instead of dispatch-table `gdpa` pointers recurses
  or crashes (`D25`, `T078`). Android layers also cannot link private `libcutils` (`T014`).
- **Fix:** Route all layer calls strictly through `gdpa` dispatch tables (`D25`),
  export `vk_icdGetInstanceProcAddr` explicitly, and use NDK/libc property shims (`T014`).
- **How to verify:** `bash scripts/selftest.sh` (`vk-bridge-transport`, `lodos-fg-flow`, `ahb_wsi_proto`).
- **Evidence:** `ai.md` (`D25`, `D27`, `R12`, `T014`, `T078`), `native/lodos-fg/README.md`

---

## Input, Keyboard & Audio

### On-screen keyboard does not auto-show or fails to type Turkish letters (`ğüşıöçİ`)

- **Cause:** Under `LODOS_OSK=squeekboard`, GTK/Firefox/Chromium only trigger
  `text-input-v3` with `GDK_BACKEND=wayland` and `--enable-wayland-ime` (`ai.md`
  line 287). Under Android Gboard/Samsung IME (`LODOS_IME=1`), `lodos-ime` must
  be running and committing UTF-8 via `zwp_virtual_keyboard` rather than raw evdev
  keycodes (`D29`, `T148`, `T154`, `T160`).
- **Fix:** Check `Settings` keyboard mode (`squeekboard` vs Android IME) and
  layout (`XKB_DEFAULT_LAYOUT=tr` via `T158`), ensure `lodos-ime` is bound in the
  guest, and avoid running a second disconnected `proot` environment (`R59`).
- **How to verify:** Run `lodos-ime` dry-run/E2E Turkish text check or inspect `keyboard.md`.
- **Evidence:** `ai.md` (`D29`, `T147`, `T148`, `T154`–`T160`), `docs/research/keyboard.md`

### Physical/touch digit keys `0–9` or `Alt`/`Left Shift` send wrong keys in `lodos-wl`

- **Cause:** `native/lodos-wl/src/input_map.rs` currently maps Android `KEYCODE_0..9`
  (`7..=16`) linearly to `2..=11` (shifting every digit by `+1`), maps `KEYCODE_ALT_LEFT` /
  `KEYCODE_ALT_RIGHT` (`57..=58`) to `KEY_LEFTSHIFT` (`42`), and maps `KEYCODE_SHIFT_LEFT` (`59`) to
  `KEY_RIGHTSHIFT` (`54`). Physical Turkish OEM punctuation keys (`71..=76`) also
  return `None`.
- **Fix:** Captured as `#[ignore = "bug: ..."]` characterization tests in `T241`
  pending dedicated `input_map.rs` fix; use Android IME commit path (`LODOS_IME=1`)
  for Turkish text entry until fixed.
- **How to verify:** Inspect `docs/research/lodos-wl-test-findings.md` and run `rustc --test native/lodos-wl/src/input_map.rs`.
- **Evidence:** `native/lodos-wl/src/input_map.rs`, `docs/research/lodos-wl-test-findings.md`

### No audio output from Linux apps

- **Cause:** Guest PulseAudio `module-pipe-sink` is not connected to host
  `lodos-audio` / `AudioBridge` (`GuestSessionService`), or `socat` / `lodos-audio-relay`
  exited (`D19`, `R24`, `T049`, `T054`, `T061`).
- **Fix:** Verify `liblodos_audio_relay.so` is staged and active in the guest
  audio startup script (preferring `lodos-audio-relay` over `socat`), and confirm
  the foreground `GuestSessionService` notification is active.
- **How to verify:** Play a test tone (`440 Hz` WAV via `aplay` / `paplay`) and
  check `dumpsys media.audio_flinger` / Android active track output.
- **Evidence:** `ai.md` (`D19`, `R24`, `T049`, `T054`, `T061`, `T087`), `docs/research/S5-audio.md`

---

## `proot`, `box64`, Hangover / Wine & Session Lifecycle

### `apt`, desktop startup, or file-heavy workloads feel very slow under `proot`

- **Cause:** `proot` intercepts path syscalls via `ptrace`, adding ~3x–10x syscall
  latency on `stat` / `open` bursts compared with native Linux (`2,285` ns vs `17,109`
  ns measured in `docs/research/zero-copy-display.md`).
- **Fix:** Use Lite mode on 4–6 GB devices (`LiteMode.kt`), let first-run extraction
  finish via native JNI `lodos-rootfs` (`1.95s` vs `199s` `T026`), and avoid unnecessary
  cold subshells. Long-term `tawcroot` (`seccomp` + `SIGSYS`) cuts `stat` cost ~7.5x.
- **How to verify:** Compare `true200` / file benchmarks in `docs/research/tawcroot.md`.
- **Evidence:** `ai.md` (`D4`, `T026`, `T176`, `T179`), `docs/research/tawcroot.md`, `docs/research/zero-copy-display.md`

### Commands launched from a second `proot` terminal cannot see the running Phosh session

- **Cause:** `proot` instances launched separately do not share session D-Bus/Wayland
  sockets or `GSETTINGS_BACKEND=memory` state unless started through the session's
  `lodos-init` supervisor (`R59`).
- **Fix:** Spawn GUI apps as `lodos-init` units or from inside the active desktop
  session (`foot` / launcher), inheriting `XDG_RUNTIME_DIR` and `WAYLAND_DISPLAY`.
- **How to verify:** Check `env` inside `foot` and query `ctl` `toplevels`.
- **Evidence:** `ai.md` (`R59`, `T045`, `T050`)

### `box64` prints `program break not found`, hits 39-bit VA warnings, or breaks stdout programs

- **Cause:** Under `proot` (`libproot-loader.so`), `/proc/self/maps` lacks a kernel
  `[heap]` VMA, Android 15 ARM64 kernels expose 39-bit VA (`CONFIG_ARM64_VA_BITS=39`),
  and `BOX64_LOG>=1` sets `stdout` byte-oriented so wide-char `wprintf` programs
  silently output nothing (`T024`). Also, rootless `proot` has no `binfmt_misc`.
- **Fix:** Always invoke x86_64 binaries explicitly as `box64 <bin>`, set `BOX64_LOG=0`
  and `BOX64_NOBANNER=1`, and pass `BOX64_DYNAREC_STRONGMEM=1` for multithreaded games.
- **How to verify:** Run `BOX64_LOG=0 BOX64_NOBANNER=1 box64 /opt/x64root/usr/bin/hello`
  per `docs/research/S4-box64.md`.
- **Evidence:** `ai.md` (`T024`), `docs/research/S4-box64.md`, `scripts/guest-box64.sh`

### Wine `wineboot` hangs downloading Mono or crashes in `proot` (`esync` / `.wcp`)

- **Cause:** Bionic `.wcp` Proton archives from Winlator/GameNative fail ABI resolution
  inside Debian glibc (`D33`, `T194`), Hangover's `wine-mono` auto-download hangs,
  and `fsync`/`ntsync` lack kernel nodes inside `proot` (`S4-wine.md`).
- **Fix:** Use glibc-targeted `hangover_11.16_debian13_trixie_arm64.tar` (`scripts/fetch-hangover.sh`)
  or Kron4ek `amd64-wow64`, initialize prefixes with `WINEDEBUG=wininet wine wineboot -u`,
  keep `/dev/shm` writable with `--sysvipc`, and start with `WINEESYNC=0`.
- **How to verify:** `bash scripts/guest-hangover-dxvk.sh` (`DRY_RUN` / prefix setup).
- **Evidence:** `ai.md` (`D33`, `T194`, `T195`, `T199`), `docs/research/S4-wine.md`, `docs/research/S4-wine-prebuilt.md`

### `systemd` services, `docker`/`flatpak`/`snap`, or kernel anti-cheat fail to run

- **Cause:** Unsolvable rootless `proot` kernel boundaries (`ai.md` `HARD LIMITS`):
  no PID1 namespaces/userns, read-only `cgroup2`, no kernel modules, and no root
  privileges. `elogind` also emits harmless `Inhibit FileNotFound` warnings under `proot` (`T021`).
- **Fix:** Use LodOS's `native/lodos-init` + `systemctl` shim (`D3`, `T031`) and
  stock `dbus` + `elogind` instead of `systemd`, and run native `.deb` / `AppImage`
  (extracted) rather than Flatpak/Snap/Docker.
- **How to verify:** Confirm `lodos-init` boots the session (`scripts/pc-guest-init.sh`)
  with zero fatal `dbus` errors.
- **Evidence:** `ai.md` (`D3`, `HARD LIMITS`, `R15`, `T021`, `T025`, `T031`)

---

## Android System Limits, Storage, Install & Dev Tooling

### Linux processes suddenly vanish or get killed in background (Android 12+)

- **Cause:** Android's **Phantom Process Killer** terminates background child trees
  exceeding ~32 processes (`R6`, `T072`), and OEM battery optimization kills `GuestSessionService`.
- **Fix:** Complete LodOS's onboarding steps (`OnboardingChecks.kt`): allow battery
  optimization exemption (`Unrestricted`) and, on Android 14+, enable **Disable child
  process restrictions** in Developer Options (or via ADB `settings put global settings_enable_monitor_phantom_procs 0`).
- **How to verify:** Re-open LodOS onboarding screen and confirm "No extra background
  restrictions were detected" (`onboarding_all_clear`).
- **Evidence:** `ai.md` (`R6`, `T072`, line 339), `android/app/src/main/res/values/strings.xml`, `docs/FAQ.md`

### Xiaomi / POCO / Redmi (`MIUI` / `HyperOS`) blocks ADB APK install or kills foreground session

- **Cause:** HyperOS GuardProvider blocks first-time `adb install` (`R7`) and MIUI
  battery/security daemons kill long-running background apps unless Autostart is allowed.
- **Fix:** Perform the first APK install manually on-device (subsequent ADB updates
  succeed once trusted), and in Security/Battery settings enable **Autostart** and
  set battery mode to **No restrictions** (`onboarding_oem_detail`).
- **How to verify:** Verify `GuestSessionService` survives 10+ minutes screen-off idle.
- **Evidence:** `ai.md` (`R7`, `T002`, `T072`), `android/app/src/main/res/values/strings.xml`

### Rootfs download fails or aborts with "Not enough storage"

- **Cause:** Upstream LXC rootfs URLs rotate roughly every 3 days (`R9`) or placeholder
  manifest URLs exist pre-release (`R28`), and `RootfsSpace.kt` enforces a `4x`
  compressed-archive free-space margin (`T079`) inside internal app storage/cache.
- **Fix:** Clear app cache / free internal storage until `>= 4x` the archive size
  is available (e.g. `~560 MB`+ for full rootfs, more for installed packages), or
  select **Lite mode** (`~76.5 MB` archive, `T100`, `T102`), and check `scripts/make-rootfs-release.sh`.
- **How to verify:** Check `df -h /data` on device and run `HttpRootfsRepo` / `RootfsSpace` JVM tests.
- **Evidence:** `ai.md` (`R9`, `R28`, `T060`, `T079`, `T100`, `T102`), `docs/research/P1-rootfs-release.md`

### Android 16+ device displays "Not 16 KB compatible" (`16 KB uyumlu değil`) dialog

- **Cause:** Newer Android 16 devices warn if any bundled `.so` inside `jniLibs`
  lacks `0x4000` (`16 KB`) ELF `PT_LOAD` alignment (`ai.md` line 338, `T140`).
- **Fix:** Build all C/Rust/Termux native shared libraries with `-Wl,-z,max-page-size=16384`
  (`-Wl,-z,common-page-size=16384` in `android/app/build.gradle.kts`) and zipalign `-P 16`.
- **How to verify:** Inspect `readelf -l <lib>.so` for every native library inside the
  APK (`Align 0x4000`).
- **Evidence:** `ai.md` (`T140`, line 338), `android/app/build.gradle.kts`

### Shell UID ADB tests fail with `EACCES` when binding path `AF_UNIX` sockets

- **Cause:** SELinux prevents `shell` (`uid 2000`) test harnesses from binding
  filesystem `AF_UNIX` paths under `/data/local/tmp` (`R13`, `T013`), whereas the
  real `untrusted_app` APK UID can freely bind under `<filesDir>/run` (`T017`).
- **Fix:** Keep real APK sockets under `<filesDir>/run`, and use `@`-prefixed
  abstract Linux sockets (`LODOS_WL_CTL=@...`, `native/unix2abstract`) with `adb forward localabstract:...`
  for `adb shell` spikes (`D15`).
- **How to verify:** Check `native/lodos-wl/src/ctl.rs` abstract socket support and `T017` notes.
- **Evidence:** `ai.md` (`D15`, `R13`, `T013`, `T017`), `native/lodos-wl/src/ctl.rs`

### Turkish locale (`tr_TR.UTF-8`) breaks `[A-Za-z]` regexes, builds, or string checks

- **Cause:** Under Turkish locale rules, case-folding `i` -> `İ` / `I` -> `ı` breaks
  ASCII character ranges `[A-Za-z]` in shell/grep/accept scripts (`D14`, `R66`).
  Separately, unescaped `'` or mismatched `%1$s`/`%1$d%%` placeholders in `android/app/src/main/res/values-tr/strings.xml`
  crash Android resource compilation or `String.format`.
- **Fix:** Always run build and test scripts with `export LC_ALL=C.UTF-8` (or `C`),
  and validate Android string resources with `python3 -I tools/check-strings.py android/app/src/main/res`.
- **How to verify:** `python3 -I tools/check-strings.py android/app/src/main/res` -> `missing=0 errors=0`.
- **Evidence:** `ai.md` (`D14`, `R66`, `T012`), `tools/check-strings.py`, `android/app/src/main/res/values-tr/strings.xml`

### Guest `elogind` logs `Inhibit FileNotFound` or zero active sessions under `proot`

- **Cause:** Rootless `proot` exposes a read-only `cgroup2` tree, preventing
  `elogind` / `polkit` from creating full cgroup login sessions (`R15`, `T021`).
- **Fix:** Safe to ignore (`T025` parked): `dbus` system bus and Phosh start and
  operate normally without `elogind` session registration.
- **How to verify:** Check guest desktop launch succeeds and `dbus-daemon` stays alive.
- **Evidence:** `ai.md` (`R15`, `T021`, `T025`)
