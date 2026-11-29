# Concrete Path to Run Hades on LodOS (Tablet First, Then Phone)

## Summary

**Hades** (Supergiant Games, 2020, Steam AppID `1145360`) is a **Platinum**-rated
64-bit Windows game on ProtonDB with both a default **DirectX 11** backend and
a built-in **Vulkan** backend (`/Vulkan` / `x64Vk` executable). Running it on
LodOS splits cleanly across our two target devices:

1. **First target — Samsung Galaxy Tab S9 Ultra (Snapdragon 8 Gen 2 / Adreno 740 / Turnip):**
   **Feasible once Wayland WSI & zero-copy display (`T220`) land.** Upstream Mesa
   Turnip (`scripts/build-turnip-glibc.sh`) already exposes Vulkan 1.4, hardware
   `textureCompressionBC`, and every feature needed by DXVK 2.x or Hades's Vulkan
   backend. Combined with LodOS's Debian 13 `trixie` ARM64EC Wine + FEX stack
   (`scripts/fetch-hangover.sh`, `scripts/guest-hangover-dxvk.sh`) or Box64 fallback
   (`scripts/guest-box64.sh`), comparable Snapdragon 8 Gen 2 containers achieve
   ~50–60 FPS at `1280x720`.
2. **Second target — POCO X7 Pro (Dimensity 8400 / Mali-G720 MC7 / PanVK):**
   **Currently blocked for full gameplay** by PanVK feature and hardware gaps
   (`docs/research/panvk-dxvk-gap.md`): `init=no` on DXVK 2.7.1 (`missing=6`),
   including missing hardware `textureCompressionBC` (required by Hades's compressed
   BCn textures on both DXVK and Vulkan) alongside `fillModeNonSolid`, `multiViewport`,
   `shaderClipDistance`, `shaderCullDistance`, and opt-in `geometryShader`.

**Licensing rule:** The user must supply their own legally purchased Steam or GOG
installation of Hades (`1145360`); LodOS never includes or redistributes proprietary
game assets.

## Hades renderer facts

- **Architectures:** Ships both 64-bit (`Hades.exe` under `x64` / `x64Vk`) and legacy
  32-bit (`x86`) Windows PE binaries (`docs/research/S4-wine.md`). Using the 64-bit
  build avoids 32-bit `4 GiB` virtual-memory exhaustion and aligns directly with
  ARM64EC FEX (`libarm64ecfex.dll`) and 64-bit Box64.
- **Graphics APIs:** Default launcher runs **DirectX 11**; passing `/Vulkan` (or
  running the `x64Vk` binary built on Confetti's The Forge) selects **Vulkan 1.1+**.
  Hades has no DirectX 12 requirement (`vkd3d-proton` is unnecessary) and no native
  Linux OpenGL build (unlike earlier Supergiant titles *Bastion* and *Transistor*).
- **Linux / ProtonDB status:** Rated [**Platinum** on ProtonDB (AppID 1145360)](https://www.protondb.com/app/1145360).
  DX11 via DXVK works cleanly with asynchronous/GPL shader compilation; the `/Vulkan`
  backend skips DXVK translation overhead and often improves frame pacing when the
  Vulkan driver handles swapchains cleanly, while controller detection occasionally
  needs `/UseNativeGaInput=true /UseNativeGaInputNoControllers=false`.
- **Textures & VRAM:** Game assets use **BCn block-compressed textures (BC1/BC3/BC7)**,
  requiring ~`1 GiB` GPU-accessible memory and `>= 4 GiB` system RAM (`8–12 GiB`
  recommended alongside Android + proot overhead) plus `~15 GiB` disk space for game
  assets and shader caches.

## Translation stack

LodOS already documents and scripts both candidate execution stacks for our Debian
13 (`trixie`) arm64 glibc proot guest:

| Layer | Primary Path (LodOS D7) | Fallback Path (T024) |
|---|---|---|
| **x86-64 -> ARM64 CPU** | **FEX** via Hangover `11.16` `libarm64ecfex.dll` (`docs/research/S4-wine-prebuilt.md`, `scripts/fetch-hangover.sh`) | **Box64** `0.3.4+` dynarec (`docs/research/S4-box64.md`, `scripts/guest-box64.sh`) |
| **Windows API (Wine)** | ARM64EC Wine `11.16` (`hangover_11.16_debian13_trixie_arm64.tar`; native ARM64 Unix DLLs) | Kron4ek Wine `11.22` `amd64-wow64` (`BOX64_LOG=0`, `BOX64_DYNAREC_STRONGMEM=1`) |
| **D3D11 -> GPU** | **DXVK 2.x** (`scripts/guest-hangover-dxvk.sh`) or native **`/Vulkan`** (`/Vulkan` bypasses D3D11 translation) | **WineD3D** over OpenGL/Zink (`docs/research/stardew-box64.md`) only as slow bring-up diagnostic |
| **WSI -> `lodos-wl`** | Guest Wayland WSI via `native/vk-bridge` (`T220` AHB zero-copy `ahb_wsi_client.c`) | Current `wl_shm` copy (`~40 FPS` ceiling noted in `docs/research/zero-copy-display.md`) |

Key notes from LodOS research:

- Reject Bionic `.wcp` builds (GameNative/Winlator archives) in the glibc guest;
  stick to Hangover glibc tarballs or Kron4ek glibc tarballs (`docs/research/S4-wine.md`).
- Keep `BOX64_LOG=0` when using Box64 fallback to prevent stdout wide-char breaks,
  and verify `BOX64_DYNAREC_STRONGMEM=1` if Box64 hits loading/thread-sync crashes.
- Under proot, test `WINEESYNC=0` first (`fsync`/`ntsync` unavailable without kernel
  support) and verify writable `/dev/shm` sizing (`docs/research/S4-wine.md`).

## GPU feature needs

Comparing Hades's DX11 (via DXVK 2.7.1) and `/Vulkan` requirements against measured
LodOS drivers (`docs/research/panvk-dxvk-gap.md`, `docs/research/panvk-missing-features-plan.md`,
`docs/research/turnip-tablet.md`):

- **Turnip on Adreno 740 (`mesa-26.2.5`, Galaxy Tab S9 Ultra):**
  - Exposes Vulkan 1.4, `textureCompressionBC = true`, `VK_EXT_robustness2`,
    `VK_KHR_pipeline_library` / `VK_EXT_graphics_pipeline_library`, `geometryShader`,
    `multiViewport`, `shaderClipDistance`, `shaderCullDistance`, and `fillModeNonSolid`.
  - **Only build gap:** `scripts/build-turnip-glibc.sh` passes `-Dplatforms=`, so either
    Wayland WSI must be enabled (`-Dplatforms=wayland`) for direct Wayland Wine Vulkan,
    or our guest ICD wrapper (`native/vk-bridge/icd/ahb_wsi_client.c`) provides swapchain
    presentation over Turnip.
- **PanVK on Mali-G720 MC7 (JimVulkan/mali-panvk, POCO X7 Pro):**
  - `docs/research/panvk-dxvk-gap.md` records `VERDICT dxvk-2.7.1 init=no missing=6`
    for `PAN_ARCH == 12`: missing `textureCompressionBC` (hardware absent on Mali-G720),
    `fillModeNonSolid`, `multiViewport`, `shaderClipDistance`, `shaderCullDistance`, and
    default-off `geometryShader`.
  - Even with Hades `/Vulkan` (skipping DXVK), `textureCompressionBC` decompression
    is a hard requirement because Windows PC assets ship BC1/BC3/BC7 textures rather than
    ASTC/ETC2. Software/compute BCn transcoding planned in `docs/research/panvk-missing-features-plan.md`
    (alongside `-Dplatforms=wayland` WSI) is therefore prerequisite before phone gameplay.

## Expected performance

Based on community Winlator/Mobox benchmarks on Snapdragon 8 Gen 2 (Adreno 740 + Turnip +
DXVK 2.x) and LodOS measurements:

- **Galaxy Tab S9 Ultra (Snapdragon 8 Gen 2, 12 GiB RAM):**
  - Expected **`50–60 FPS` @ `1280x720`** once shaders compile (`VK_EXT_graphics_pipeline_library`
    reduces combat hitching). Expect slight proot syscall overhead on asset loads
    (comparable to `~3.6x` dynarec CPU loop factor measured in `docs/research/S4-box64.md`,
    better under FEX ARM64EC because Wine Unix syscalls stay native ARM64).
  - **Display headroom:** Current `wl_shm` copy caps smooth presentation around `~40 FPS`
    (`docs/research/zero-copy-display.md`), so `T220` AHB zero-copy + `ASurfaceTransaction`
    fullscreen fast path (`docs/research/surfaceflinger-present.md`) is needed to hold
    locked `60 FPS` without thermal throttling.
- **POCO X7 Pro (Dimensity 8400, Mali-G720 MC7, 12 GiB RAM):**
  - After BCn compute transcoding (`panvk-missing-features-plan.md`) and `T220` zero-copy
    land, expect **`30–45 FPS` @ `1280x720`** (limited by Mali BCn decode overhead,
    PanVK compute geometry emulation where used, and `lodos-wl` thermals). Compare
    similar `30–60 FPS` target estimates in `docs/research/stardew-box64.md`.
- **Storage & RAM budget:**
  - `~15 GiB` game files + `~1.5 GiB` Debian/Hangover/DXVK prefix + shader cache (`~20 GiB`
    free `/data` space safe margin; POCO X7 Pro fixture shows `170 GiB` free).
  - `~2.5–3.5 GiB` peak RSS (Wine + FEX/Box64 JIT + Mesa/DXVK + `lodos-wl`), comfortably
    within `12 GiB` devices when Android phantom-process limits are disabled.

## Plan

### Phase 1 — Tablet Bring-Up (Adreno 740 / Turnip)

1. **Enable Vulkan WSI presentation (T220 + Turnip):** Finish `T220` guest `ahb_wsi_client.c`
   -> host `ahb_server.rs` -> `lodos-wl` AHB display (accept: `tools/frame-stats.py`
   reports `>= 55 FPS` on `glmark2`/Vulkan cube at `1280x720`).
2. **Stage Hangover 11.16 + DXVK in tablet guest:** Run `scripts/fetch-hangover.sh` and
   `scripts/guest-hangover-dxvk.sh` inside the trixie guest; verify `wine64 wineboot -u`
   with `WINEDEBUG=wininet` succeeds (accept: clean exit 0, `dxgi.dll`/`d3d11.dll` loaded).
3. **Headless/windowed Hades DX11 smoke test:** User stages legally owned Hades copy;
   launch `Hades.exe` under Hangover + DXVK @ `1280x720` with `tools/frame-stats.py`
   logging (accept: main menu renders, zero `VK_ERROR_DEVICE_LOST`, log captures `FRAME`
   lines).
4. **Compare `/Vulkan` vs DX11+DXVK pacing & input:** Run 5-minute Tartarus combat pass
   under both DX11+DXVK and `/Vulkan` (`/UseNativeGaInput=true`); compare `p95`/`p99`
   and stutter % with `tools/frame-stats.py --compare`, and verify controller/touch
   mapping (`input_map.rs`).
5. **Enable `ASurfaceTransaction` game mode (`surfaceflinger-present.md`):** Measure delta
   via `tools/frame-stats.py --compare` to verify zero compositor blit overhead.

### Phase 2 — Phone Bring-Up (Mali-G720 / PanVK)

6. **Close PanVK BCn & DXVK gaps (`docs/research/panvk-missing-features-plan.md`):**
   Land `textureCompressionBC` compute transcoding first, plus WSI/geometry/clip/cull
   items needed by `tools/vk-gap.py` until `dxvk-2.7.1 init=yes`.
7. **Run Hades `/Vulkan` + DXVK probe on POCO X7 Pro:** Repeat steps 3–4 logging frame
   pacing with `tools/frame-stats.py`, capping at `960x544` or `1280x720` if GPU-bound.

## Risks

- **Zero-copy WSI bottleneck (`wl_shm`):** Without `T220` AHB zero-copy display, CPU
  readback/copy caps frame rate near `~40 FPS` and doubles memory bandwidth pressure.
- **39-bit VA / `MAP_32BIT` / no `[heap]` under `proot` (`docs/research/S4-box64.md`):**
  Windows games expecting 48-bit VA or fixed low addresses can trip under `proot`
  without `tawcroot` (`docs/research/zero-copy-display.md`) or carefully tuned
  Hangover/FEX memory layout.
- **Android Phantom Process Killer (`R6`):** Background/child Wine + wineserver processes
  can be killed on Android 12–15 unless Developer Options disables child-process restrictions.
- **PanVK missing hardware features (`R2`):** Mali-G720 lacks BCn and wireframe HW;
  compute BCn decompression adds shader/VRAM overhead relative to Adreno 740.
- **Shader compilation stutter & audio/codec DLLs:** Uncached DX11/Vulkan pipelines
  stall first combat rooms unless GPL + cached DXVK/Mesa pipelines persist inside prefix;
  missing `wine-mono` or `xactengine`/MF audio stubs can mute voices if prefix setup is
  incomplete.

## References

1. [ProtonDB — Hades (Steam AppID 1145360)](https://www.protondb.com/app/1145360)
2. [FEX-Emu ARM64EC Development Guide](https://wiki.fex-emu.com/index.php/Development:ARM64EC)
3. [AndreRH/hangover (Debian 13 trixie arm64 releases)](https://github.com/AndreRH/hangover)
4. [ptitSeb/box64 Wine Documentation](https://github.com/ptitSeb/box64/blob/main/docs/WINE.md)
5. [Kron4ek/Wine-Builds](https://github.com/Kron4ek/Wine-Builds/releases)
6. [doitsujin/dxvk Driver Support Matrix](https://github.com/doitsujin/dxvk/wiki/Driver-support)
7. [Mesa Turnip Freedreno/KGSL (`mesa-26.2.5`)](https://gitlab.freedesktop.org/mesa/mesa/-/tree/mesa-26.2.5/src/freedreno/vulkan)
8. [JimVulkan/mali-panvk](https://github.com/JimVulkan/mali-panvk)
9. [brunodev85/Winlator](https://github.com/brunodev85/Winlator)
10. [The Forge (Supergiant Hades Vulkan renderer origin)](https://github.com/ConfettiFX/The-Forge)
11. Local context: `docs/research/S4-box64.md`, `docs/research/S4-wine.md`, `docs/research/S4-wine-prebuilt.md`, `docs/research/stardew-box64.md`, `docs/research/panvk-dxvk-gap.md`, `docs/research/panvk-missing-features-plan.md`, `docs/research/turnip-tablet.md`, `docs/research/zero-copy-display.md`, `docs/research/surfaceflinger-present.md`, `scripts/fetch-hangover.sh`, `scripts/guest-hangover-dxvk.sh`, `scripts/guest-box64.sh`, `scripts/build-turnip-glibc.sh`, `native/lodos-wl/src/ahb_server.rs`, `native/lodos-wl/src/input_map.rs`, `native/vk-bridge/icd/ahb_wsi_client.c`, `tools/frame-stats.py`, `tools/vk-gap.py`.
