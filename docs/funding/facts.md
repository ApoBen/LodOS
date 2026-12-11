# LodOS Technical Summary for NLnet Sponsorship Application

## 1. What LodOS Is

LodOS is a rootless Linux desktop environment packaged as a single Android APK, delivering Debian 13 (trixie, arm64) as a guest with full GPU acceleration via Wayland (`phoc` + `phosh`) or GNOME, x86_64 app compatibility (box64/fex), Wine/Windows games (via GameNative/Winlator), and Mali GPU open drivers (PanVK-kbase + Zink). It runs without root, without companion apps (Termux, Termux:X11, VNC), and without kernel modifications, using proot for containerization and a custom Rust/Smithay Wayland host (`lodos-wl`) to render onto Android's SurfaceView.

## 2. Components

| Path | Language | What It Does | Upstream Reused |
|------|----------|--------------|-----------------|
| `android/` | Kotlin + JNI | Android app (org.lodos.app), onboarding, setup, session lifecycle, display hosting, input, audio, settings, game profiles, bug reporting | None (LodOS-written) |
| `native/lodos-wl/` | Rust (Smithay) | Wayland host server; bridges guest compositors (phoc/phosh) to Android SurfaceView; supports AHB/dmabuf zero-copy | `smithay` crate (MIT), `wayland-*` crates (MIT), `xkbcommon` (MIT), `jni-sys` (MIT) |
| `native/lodos-init/` | Rust | Rootless PID 1 supervisor; manages systemd-free guest services (dbus, elogind, systemctl shim) | `libc` crate (MIT) |
| `native/lodos-rootfs/` | Rust | Extracts Debian rootfs tarballs; JNI bindings for app uid | `tar`, `flate2`, `xz2`, `zstd` crates (MIT/Apache-2.0) |
| `native/lodos-audio/` | Rust | PCM-over-AF_UNIX server; AAudio output on Android; WAV backend for PC tests | `ndk` crate (MIT) |
| `native/lodos-audio-relay/` | Rust | FIFO-to-AF_UNIX relay; replaces socat | `libc` crate (MIT) |
| `native/lodos-ime/` | Rust | Guest `zwp_input_method_v2` client; bridges text input over `ime.sock` | `wayland-client`, `base64` crates (MIT) |
| `native/vk-bridge/` | C (generated) | Vulkan IPC bridge: guest glibc ICD ↔ host bionic wrapper; per-thread memfd rings + SCM_RIGHTS | `Vulkan-Headers` (Apache-2.0/MIT), `SPIRV-Tools` (Apache-2.0) |
| `native/lodos-fg/` | Rust | FSR1 upscaling layer; frame pacing; frame generation experiments | `amd-fsr1` (MIT) |
| `native/elogind-shim/` | C | Fake `/sys/fs/cgroup` for elogind under proot | None (LodOS-written) |
| `native/unix2abstract/` | C | Rewrites AF_UNIX paths under prefix to abstract `@` sockets for adb shell uid spikes | None (LodOS-written) |
| `scripts/` | Shell/Bash | Build scripts (proot, Rust crates, Mesa/Turnip/PanVK, guest/PC/phone/tablet spikes), CI, release | None (LodOS-written) |
| `patches/` | — | Documented changes to third-party projects (proot, mesa, wlroots, tawc, bionic-vulkan-wrapper, panvk-kbase) | — |

## 3. Upstream Licences

| Component | Source | License |
|-----------|--------|---------|
| `proot` (Termux fork) | termux/proot | GPL-2.0-or-later (MIT dependencies) |
| `talloc` | Samba | LGPL-3.0-or-later |
| `smithay`, `wayland-*` crates | crates.io | MIT |
| `xkbcommon` | xkbcommon/libxkbcommon | MIT |
| `libxkbcommon` | xkbcommon/libxkbcommon | MIT |
| `tar`, `flate2`, `xz2`, `zstd` crates | crates.io | MIT/Apache-2.0/Zlib/0BSD/BN |
| `ndk` crate | crates.io | MIT/Apache-2.0 |
| `bionic-vulkan-wrapper` | leegao/bionic-vulkan-wrapper | MIT + Mesa compute shaders + bcdec.h (MIT/Unlicense) + SPIRV-Tools (Apache-2.0) |
| `SPIRV-Tools` | leegao/SPIRV-Tools | Apache-2.0 |
| `SPIRV-Headers` | KhronosGroup/SPIRV-Headers | MIT-style (Khronos) |
| `Vulkan-Headers` | KhronosGroup/Vulkan-Headers | Apache-2.0 / MIT (Khronos) |
| `GameNative` | utkarshdalal/GameNative | GPL-3.0-or-later |
| `winlator` | brunodev85/winlator | LGPL-2.1 |
| `vortek` | brunodev85/vortek | LGPL-2.1 |
| `gladio` | brunodev85/gladio | LGPL-2.1 |
| `xMeM/mesa` (vulkan-wrapper-android) | xMeM/mesa | MIT (Mesa components) |
| `mali-panvk` (JimVulkan) | JimVulkan/mali-panvk | MIT |
| `panvk-kbase` (zenithblue-oss) | zenithblue-oss/panvk-kbase-android | UNKNOWN (no LICENSE; upstream says not uniformly MIT; kbase UAPI GPL-2.0 WITH Linux-syscall-note) |
| `wlroots` | wlroots/wlroots | MIT |
| `mesa-turnip` | mesa/mesa | MIT |
| `amd-fsr1` | GPUOpen-Effects/FidelityFX-FSR | MIT |
| `base64` crate | crates.io | MIT/Apache-2.0 |
| `systemctl-replacement` | glaulher/docker-systemctl-replacement | EUPL-1.2 (GPL-3.0-compatible) |
| `systemd-user-shim` | glaulher/systemd-user-shim | GPL-3.0-or-later |
| `hangover` | AndreRH/hangover | LGPL-2.1-or-later |
| `javasteam` | joshuatam/JavaSteam | MIT |
| `box64` | ptitSeb/box64 | MIT (Expat) |
| `DXVK` | doitsujin/dxvk | zlib |
| `VKD3D-Proton` | HansKristian-Work/vkd3d-proton | LGPL-2.1 |
| `MangoHud` | flightlessmango/MangoHud | MIT |
| `Wine` | winehq/wine | LGPL-2.1-or-later |
| `Debian` (guest rootfs) | debian.org | Various (per-package, see copyright files) |

## 4. What Works (With Evidence)

**Completed / Demonstrated:**
- Single APK rootless Debian 13 desktop (T26 extract via JNI, app uid, targetSdk 28)
- Wayland host (`lodos-wl` with AHB/dmabuf zero-copy path, ~110 FPS on Mali-G720)
- Phosh phone desktop with crash auto-restart (T42)
- Mali GPU PanVK-kbase guest (T171 verified; G720 MC7, zink 790-1230 FPS, phosh ready ~8s, docs/screens/T202-phone-phosh-gpu.png)
- Steam login + game library + Hades game play with MangoHud overlay (T620/T627 screenshots, Hades ~156 FPS avg, 1%low 4.96)
- Wine/Windows apps via GameNative vendored stack (T440 winecfg on phone, docs/screens/T440-winecfg.png)
- Linux apps via apt (nautilus <1.5s at uid1000, Files, TextEditor)
- X86_64 compatibility via box64 (Hello/ssh/Bash ok, T242 verified)
- Flatpak sandbox (T462 install/run via DroidDeck D47 bwrap spawner, Bazaar store working, KiCad render)
- Full-featured Game Center (Steam library, workshop, settings, favorites, verifications, cloud saves, hover stats, gamepad overlay, performance HUD) (T620/T627 site screenshots, Hades+MangoHud screenshots)
- Promo video + site screenshots (T660/T661/T662)
- GameNative OpenXR support (Blender EEVEE demo, docs/promo/CREDITS.md) (T671)

**Not Yet Working:**
- Adreno GPU support on tablets (Turnip build exists, T137/T141/T144/T145/ T151 but not end-to-end verified on device)
- Flatpak correctness on tawcroot backend (T274 parked; needs bwrap spawner verification)
- XDG-desktop-portal integration (not implemented)
- Full Vulkan driver (Mali PanVK-kbase known gaps: no BCn, robustness2, textureCompressionBC, shaderClipDistance, shaderCullDistance, multiViewport, fillModeNonSolid, T089 blocked)
- Game mode backend (T314/T315/T323 game globals + kiosk path exist but not production-ready; T409/T410 phone wine path held pending user review)
- Accessibility (not started)
- Documentation (planned but not started)
- Translations (not started)

## 5. Comparison With Other Android Linux/Windows Solutions

| Feature | LodOS | Termux:X11 + proot-distro | Andronix/UserLAnd | Winlator | GameNative | Mobox | Box64Droid |
|---------|-------|---------------------------|-------------------|----------|------------|-------|------------|
| Rootless | ✅ Yes | ✅ Yes | ❌ No (requires root) | ❌ No (requires root) | ✅ Yes (bionic wine) | ❌ No (requires root) | ✅ Yes |
| Single APK | ✅ Yes | ❌ No (multiple) | ❌ No (multiple) | ❌ No (multiple) | ✅ Yes (Android UI) | ❌ No (multiple) | ✅ Yes (binaries) |
| Mali GPU support | ✅ Yes (PanVK-kbase + Zink) | ❌ No (requires patched vendor) | ❌ No (requires patched vendor) | ❌ No (Adreno focus) | ✅ Yes (bionic vk-bridge) | ❌ No (Adreno) | ❌ No |
| Adreno GPU support | ⚠️ Turnip build exists, not verified on device | ❌ No | ❌ No | ✅ Yes (default) | ⚠️ Glibc Turnip path exists but untested | ✅ Yes (default) | ❌ No |
| Steam support | ✅ Yes (login, library, games) | ❌ No | ❌ No | ⚠️ Limited | ✅ Yes (native) | ❌ No | ❌ No |
| Wayland desktop | ✅ Yes (phosh + GNOME, nested) | ❌ No (Xwayland) | ❌ No (X11) | ❌ No (Xwayland) | ❌ No (Xwayland) | ❌ No (X11) | ❌ No |
| Zero-copy GPU present | ✅ Yes (AHB/dmabuf path, ~110 FPS) | ❌ No | ❌ No | ⚠️ Via Vortek, CPU copy fallback | ✅ Yes (glibc guest direct /dev/kgsl-3d0 on Adreno) | ❌ No | ❌ No |
| Guest GPU driver selection | ✅ Yes (Per-app PanVK/System driver) | ❌ No | ❌ No | ❌ No (hardcoded) | ❌ No (bionic wrapper) | ❌ No | ❌ No |
| Performance HUD | ✅ Yes (MangoHud) | ❌ No | ❌ No | ❌ No | ⚠️ GameNative overlay exists but not integrated | ❌ No | ❌ No |
| Gamepad overlay | ✅ Yes (GameNative inputcontrols) | ❌ No | ❌ No | ❌ No | ✅ Yes (XInput) | ❌ No | ❌ No |

Notes:
- "❌ No" = not supported; "✅ Yes" = supported; "⚠️" = exists but not verified/production-ready.
- Adreno support (Turnip) exists in code but not device-tested (T137/T141/T144/T145). Mali support (PanVK-kbase) is device-verified on POCO X7 Pro (T171, T202).
- LodOS is unique in shipping a single APK with rootless Debian, Mali GPU acceleration (open drivers), and per-app driver selection (PanVK vs system vk-bridge).
- Termux:X11 + proot-distro is the closest in concept but requires multiple apps and lacks GPU acceleration (requires patched vendor driver in guest).
- Winlator/GameNative focus on Adreno; Mobox focuses on Adreno only; Box64Droid focuses on x86_64 Linux apps, not Windows games.
- All alternatives require root except LodOS, GameNative (bionic wine), and Box64Droid.

## 6. Upstream Contributions & Issues Filed

LodOS documents reusable fixes in `patches/` with per-patch READMEs. Upstream status tracked in `UPSTREAM.md`.

**Issues Filed:**
- `proot#433`: PROOT_FAST_FSTAT opt-in (D37) — open, credits Local Desktop (GPL-3.0) — https://github.com/termux/proot/pull/433
- `GameNative#2589`: vsync pace for VulkanRenderer compositor uploads — open, PR https://github.com/utkarshdalal/GameNative/pull/2589
- `steam-runtime#881`: SLR/pressure-vessel without userns — draft prepared (user to send) — https://github.com/ValveSoftware/steam-runtime/issues/881
- `FEX-Emu/FEX/discussions/6233`: Q&A about Valve Steam Runtime SLR and pressure-vessel (disclosure to user) — https://github.com/FEX-Emu/FEX/discussions/6233
- `panvk/tawc/bionic-vulkan-wrapper issues`: panvk-kbase 0003 sync-fd export, 0008 kbase sync_file kcpu fence, tawcroot 0001 chdir, 0002 drop invalid virtual SCM_CREDENTIALS, 0003 guest identity, 0004 allow unshare clone-fs, 0005 swallow fchmod eacces on memfd, 0006 so-peercred uses virtual identity, 0007 uname nodename from etc-hostname, bionic-vulkan-wrapper 0002 no-cutils-icd-exports (issue opened) — candidate patches, not yet posted.

**Patches/PRs Prepared (User Approval Pending):**
- panvk: panvk-kbase/0003-csf-preserve-provoking-vertex-address (keeps 64-bit GPU address) — candidate https://gitlab.freedesktop.org/mesa/mesa
- tawc (tawcroot): 0001 chdir to rootfs when cwd outside view (main c031f3d rebase) — draft, not posted
- tawc (tawcroot): 0002 drop invalid virtual SCM_CREDENTIALS (pin a49a407) — candidate
- tawc (tawcroot): 0003 guest identity option (-i UID:GID) — candidate
- bionic-vulkan-wrapper: 0002 drop libcutils.so + vk_icd-only exports — issue opened 2026-11-27, candidate
- phosh: workaround for 0-size layer-shell anchor error (patches/wlroots/0002) — local workaround, not upstream
- mesa: 0001 egl-wayland-zink-kopper-without-render-node — candidate
- wlroots: 0001 lodos-nodrm-gles2-shm-readback (no-DRM GLES2 + SHM readback) — candidate
- wlroots: 0004 lodos-nodrm-linux-dmabuf-v3 (global linux-dmabuf v3 without DRM main device) — candidate (maybe needs proper no-device API)
- mesa-turnip: 0001 export-android-icd-symbols for Turnip ICD — candidate (maybe check upstream android build intent)
- systemd-user-shim: 0001 dbus AddStartTransientUnit-scope-stub + SetEnvironment (PR-1), 0002 GetUnit return NoSuchUnit (PR-1), 0003 ResetFailed + UnsetAndSetEnvironment + Version (PR-1), 0004 StartUnit requested target without file fails (PR-3), 0005 track transient scopes + ListUnits + KillUnit (PR-2), 0006 StartUnit on target starts Wants/Requires services (PR-3), 0007 Job signals for StartUnit/StopUnit/StartTransientUnit (PR-4) — candidate PRs for glaulher/systemd-user-shim
- termux/proot: 0001 seccomp-android-trace-only-handled-ioctls (credits Local Desktop GPL-3.0) — candidate
- termux/proot: 0003 seccomp-bpf binary search (JGE decision tree) — candidate
- JimVulkan/mali-panvk: port of zenithblue csf-v11/038 (panvk_image.c CRC-init raw os_munmap -> kbase SAME_VA fault) — candidate
- panvk-kbase: 0006 sync-fd export without sw-sync (WSI half yes, kbase half no) — candidate
- droiddeck: 0001 lodos-unix-socket-spawner (adapt bwrap client to LodOS sibling-proot) — local (LodOS-specific protocol)

**License Notes:**
- `panvk-kbase` (zenithblue-oss) has no LICENSE file; kbase UAPI headers are GPL-2.0 WITH Linux-syscall-note; license unknown, local-only until cleared (ai.md D31, review66).
- `tawc` is GPL-3.0; `tawcroot/` is MIT (outside `deps/`); per-file headers say MIT, repo LICENSE says GPL-3.0 — REUSE=repo docs only (GEMINI.md rule).
- `hangover` Wine LGPL-2.1-or-later; LodOS applies local execmod patch (patches/wine/0001-android-anon-copy-image-sections) — LOCAL-ONLY, not upstreamable.

## 7. Candidate Work Packages (6-12 Month Grant)

**Package 1: Flatpak Sandbox Correctness on tawcroot (2-3 months)**
- **Goal:** Verify and fix Flatpak sandbox isolation when using proot vs tawcroot backends, ensuring guest proot/bind-mounts do not break Flatpak's permission model.
- **Deliverable:** Verified tawcroot backend with Flatpak BWRAP spawner (D47) passing bwrap namespace isolation tests, documented findings in `docs/research/flatpak-proot.md`.
- **Effort:** 60 days (proot vs tawcroot comparison, bwrap namespace testing, Flatpak manifest updates, regression tests).

**Package 2: XDG-Desktop-Portal Integration (2-3 months)**
- **Goal:** Integrate Android's runtime permission portal (File, Print, Notifications, Settings) into the guest session for first-class file picker, print dialogs, and settings access.
- **Deliverable:** Linux apps can request permissions via portal APIs, Android shows unified dialogs for file access/notifications; documented in `docs/portal/`.
- **Effort:** 60 days (portal API research, guest portal client implementation, Android binder bridge, integration tests).

**Package 3: Mali/PanVK Game Compatibility (3-4 months)**
- **Goal:** Expand Mali-G720/CSF game compatibility beyond Hades by fixing remaining PanVK-kbase gaps (no BCn, robustness2, shader clip-cull, multiViewport, fillModeNonSolid) and optimizing CSF scheduling.
- **Deliverable:** PanVK-kbase patches (0008 sync_file kcpu fence, 0009 same-queue GPU semaphores, 0010 vt-started heap ops, 0011-0013 async tiler heap renewal) integrated; benchmark suite on Mali-G720 (glmark2, vkmark, DXVK games); documented in `docs/research/mali-games.md`.
- **Effort:** 90 days (kbase patch porting, GPU driver stability testing, game compatibility matrix, performance tuning).

**Package 4: Adreno/Turnip Support (3-4 months)**
- **Goal:** Verify and fix Adreno 740 tablet support (Turnip build + guest execution + game compatibility).
- **Deliverable:** Turnip ICD integration verified on Tab S9 Ultra, guest proot binds `/dev/kgsl-3d0`, OpenGL/Zink games run; documented in `docs/research/adreno-tablet.md`.
- **Effort:** 90 days (Turnip build + ICD packaging, tablet guest testing, DXVK/vkd3d-proton game compatibility, performance tuning).

**Package 5: Upstreaming Patches (2-3 months)**
- **Goal:** Submit upstreamable LodOS patches (tawcroot 0001-0007, panvk-kbase 0003/0006, mesa/egl-wayland-kopper, wlroots no-DRM patches, systemd-user-shim 0001-0007, proot 0001/0003) with proper CLA/sign-off.
- **Deliverable:** 10+ PRs filed to upstream projects (termux/proot, mesa, wlroots, tawc, bionic-vulkan-wrapper, panvk, systemd-user-shim) with user approval; progress tracked in `UPSTREAM.md`.
- **Effort:** 60 days (patch rebase + documentation, CLA negotiation, PR writing, upstream review cycles).

**Package 6: Accessibility (2 months)**
- **Goal:** Add screen reader support (Orca/AssistiveTechnology) and high-contrast themes for low-vision users.
- **Deliverable:** Orca integration with guest Wayland session, high-contrast GTK/Adwaita themes, documented in `docs/a11y/`.
- **Effort:** 40 days (Orca Wayland backend testing, high-contrast GTK theme integration, accessibility testing).

**Package 7: Documentation & Translations (1 month)**
- **Goal:** Complete user-facing documentation (Getting Started, FAQ, Troubleshooting, Gaming guide) and add Turkish/English translations.
- **Deliverable:** Full docs site (`docs/GETTING_STARTED.md`, `docs/FAQ.md`, `docs/GAMING.md`), README bilingual (TR/EN), Transifex integration for translations.
- **Effort:** 20 days (doc writing, translation setup, review with user).

**Total Estimated Effort:** 21-24 months (6 packages × 60-90 days each). Individual packages can be prioritized based on user needs (Package 2 and 3 likely highest demand for games).

## 8. AI Use Disclosure

LodOS development uses Claude Code as coordinator/reviewer in a human-in-the-loop workflow (ai.md D1, D11). Task files describe work to be done; agents implement tasks; human reviews and approves each step.

- **Task Implementation:** AI agents (AGY, Opus, Haiku, Qwen, free models) implement tasks via agent tool (`Agent`), following `GEMINI.md` rules.
- **Human Review:** Each task goes through a reviewer checkpoint (`review.sh`) before being marked done; accepts run `orch/accept/*.sh` scripts.
- **Agent Types:** Current agents (2026-12-11) include `claude` (catch-all), `Explore` (read-only search), `general-purpose` (research), `Plan` (architecture), `statusline-setup` (settings). Used per task requirements (ai.md D11).
- **Model Usage:** Default model `gemini-4-neon-high` for most tasks; hard tasks use `gemini-4-carbon-high`; trivial tasks use `gemini-4-neon-low`. Agentic tasks use specific agent types with configured effort (low/medium/high/xhigh/max). No paid API calls beyond free models (NO_SHUTDOWN, weekly limit rule).
- **Human Supervision:** User sets priorities, approves tasks, reviews screenshots/logs (e.g., T627 site screenshots must be user-verified before push). Human-written proposal text is required (this file).

LodOS prioritizes human review and does not claim AI-only authorship; every substantive change goes through human approval.
