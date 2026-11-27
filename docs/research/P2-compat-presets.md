# P2 compatibility presets: Box64, Wine and graphics wrappers

Research snapshot: 2026-11-28. The settings below are starting points for LodOS's glibc guest, not benchmark claims. Android app defaults and game-specific presets evolve quickly; pin source revisions and rerun title/device checks before adopting them. The JSON companion is a small, re-derived policy table, not a dump of upstream preset data.

## Sources, revisions and licenses

| Source | URL and revision inspected | License | Copy/reuse decision |
|---|---|---|---|
| Winlator app | [brunodev85/winlator-app](https://github.com/brunodev85/winlator-app), `f8a211ce7fd776de9a2642b45d166016876eaa86` (main) | LGPL-2.1 (repository declaration) | GPL-3 compatible. Can reuse code with LGPL obligations, but do not transplant app UI/config blobs blindly; derive desired values and retain attribution/notices. |
| Winlator project | [brunodev85/Winlator](https://github.com/brunodev85/Winlator), `30aafbdb9eea47b92669201621e03cd2cf04540d` (main) | MIT (project source declaration; bundled components have separate licenses) | GPL-3 compatible. Learn container defaults and wrapper selection. Binary bundles and individual components need their own license audit. |
| GameNative | [utkarshdalal/GameNative](https://github.com/utkarshdalal/GameNative), `14c590537e29b0e31a02a69490e464db48ec7f53` (v1.4.1 tag) | GPL-3.0-or-later project license; repository LICENSE also contains notices/licenses for included projects | GPL-compatible. Its `box64_env_vars.json` documents UI-supported knobs, and its launcher shows per-title env application. Re-derive a smaller table; avoid copying code/data wholesale without checking file provenance. |
| Box64 | [ptitSeb/box64](https://github.com/ptitSeb/box64), `21cf1b4f98c5f0975b191bb2dea8e0961db2d46f` (main) | MIT | GPL-3 compatible; settings and meanings may be used with attribution where appropriate. Box64 docs distinguish Linux and WoW64 availability. |
| DXVK | [doitsujin/dxvk](https://github.com/doitsujin/dxvk), moving upstream docs/release notes | zlib | GPL-3 compatible. Treat documented env names as interface references; don't bundle a binary without its matching source and notices. |
| VKD3D-Proton | [HansKristian-Work/vkd3d-proton](https://github.com/HansKristian-Work/vkd3d-proton), moving upstream docs | LGPL-2.1 | GPL-3 compatible. Audit bundled binaries/notices and modifications. |
| Wine | [wine-mirror/wine](https://gitlab.winehq.org/wine/wine), moving upstream docs | LGPL-2.1-or-later | GPL-3 compatible with LGPL terms and notices. |

Winlator and GameNative are useful references for Android-container integration, Box64 preset categories, wrapper selection and per-game configuration. Their Android launch paths may rely on Bionic, Android-specific drivers, packaged Wine builds or container layouts; those assumptions do not transfer to LodOS's Debian/glibc guest. We may copy GPL-compatible code only when we can meet that component's exact license obligations. This task's presets are re-derived configuration proposals and contain no copied game config payload or upstream code.

## Box64 controls and suggested profiles

The official Box64 usage guide documents environment variables and `box64.box64rc`; an rc section can match an executable and override environment values for that executable. On regular Linux builds, per-user rc settings override system rc settings, which override environment variables. Confirm which variables exist in the pinned build: some are build- or Wow64-specific. Box64's defaults are generally the safest first run.

| Knob | Meaning / risk | Stable | Balanced | Performance |
|---|---|---:|---:|---:|
| `BOX64_DYNAREC` | Enable dynamic recompilation; build-dependent default is enabled on supported targets. | `1` | `1` | `1` |
| `BOX64_DYNAREC_SAFEFLAGS` | Safer x86 flags handling; `2` is a conservative choice, `0` may gain speed but can expose flag edge cases. | `2` | `1` | `0` (opt-in experiment) |
| `BOX64_DYNAREC_STRONGMEM` | Additional memory barriers for x86 memory ordering; higher values trade speed for stricter ordering. | `1` | `0` | `0` |
| `BOX64_DYNAREC_BIGBLOCK` | Dynarec block building aggressiveness; larger blocks can improve throughput but hurt compatibility, especially JIT-heavy titles. | `0` | `1` | `2` |
| `BOX64_DYNAREC_FORWARD` | Maximum forward gap while building a block; larger search can produce larger blocks. | `128` | `256` | `512` |
| `BOX64_DYNAREC_FASTNAN` | Skip x86-specific NaN behavior for speed. | `0` | `1` | `1` |
| `BOX64_DYNAREC_FASTROUND` | Relax x86 edge-case rounding for speed. | `0` | `1` | `1` |

These values are proposed profiles, not claimed Winlator/GameNative exact mappings. `stable` favors safer semantics, `balanced` changes only common speed knobs, and `performance` accepts more risk. Start with upstream defaults if a game fails; change one variable at a time. Avoid `BOX64_DYNAREC_ALIGNED_ATOMICS=1` as a general preset: it can SIGBUS on unaligned LOCK-prefixed operations. Do not set `BOX64_DYNAREC_PAUSE`/purge behavior globally without measuring the device's power and latency effects. GameNative's UI schema is a useful inventory, not proof that every setting is supported by every Box64 build.

## Wine, DXVK and VKD3D environment

- Set a stable, writable `WINEPREFIX` per game/runtime. Keep `HOME`, `TMPDIR`, `XDG_RUNTIME_DIR` and wineserver paths consistent for parent and child processes. Start with synchronization options disabled in the rootless proot path; test esync separately and retain the normal wineserver fallback. fsync/ntsync need kernel support not established inside this guest.
- `WINEDLLOVERRIDES` uses comma-separated DLL rules with native/builtin order (for example `d3d11=n,b`); add only a title-specific override when logs/reproduction show the need. Keep it out of generic defaults.
- DXVK translates D3D8/9/10/11 to Vulkan. `DXVK_HUD` is diagnostic display configuration; leave unset for normal profiles. Common diagnostic switches include `DXVK_LOG_LEVEL`; use only while capturing a reproducible issue. Wrapper choice belongs to the title: use DXVK for D3D9-11 only when Vulkan features and driver behavior pass, and WineD3D as a compatibility fallback where its OpenGL path is viable.
- VKD3D-Proton translates D3D12 to Vulkan; its `VKD3D_CONFIG` options and logging controls should be title-specific diagnostics, not universal environment defaults. D3D12 requires a sufficiently capable Vulkan stack and is not implied by DXVK working.
- Wrapper selection is mutually exclusive per Direct3D API/prefix setup. Preserve original DLLs and allow reverting overrides. Do not force `d3d11` or `dxgi` native DLL overrides globally.

## Mali-G720 and driver workarounds

The measured Mali-G720 report is [mali-g720-vk.md](mali-g720-vk.md). It exposes Vulkan 1.3 but lacks `VK_EXT_robustness2`, BC texture formats, shader clip/cull distance, multiViewport and several other features. As [S4-wine.md](S4-wine.md) notes, a Vulkan version string alone does not satisfy modern DXVK/VKD3D. Current DXVK/VKD3D should therefore not be the Mali default. The measured driver also lacks BCn compression, so texture transcoding, clip/cull lowering, robustness emulation, viewport limitations and pipeline fallback need explicit investigation; no Box64 env preset can repair these driver gaps.

Winlator/GameNative Android variants often select device-specific graphics drivers or wrapper forks. Their Adreno Turnip configurations do not apply to Mali. Keep Vulkan wrapper disabled or select WineD3D where supported until capability probes and actual game tests establish a working route. Do not ship a vendor-specific workaround merely because it appears in an Android app preset; record device, driver version, wrapper version, game API and failure/success evidence.

## Per-game examples and data policy

`data/compat/presets.json` includes the three generic profiles and two launch examples: Hades (the project's first target) starts conservatively with WineD3D/no forced DLL overrides, while `D8` is a placeholder title record intentionally on stable settings until its exact executable/API is identified. These are suggested launch metadata, not verified compatibility claims. GameNative advertises automatic known configs, but any such entry must be independently attributed, licensed and tested before inclusion. We can copy factual variable names and meanings from upstream docs, subject to ordinary attribution; do not copy proprietary game assets, undocumented community blobs, or whole preset datasets without verifying provenance and the source license. Re-derive LodOS defaults from official Box64/Wine/DXVK/VKD3D docs and measurements.

## References

## Compat presets loader

The Android app packages `data/compat/presets.json` as the `presets.json` asset, keeping that file as the single source of truth. `CompatPresets` accepts schema version 1, exposes each preset's DXVK wrapper as metadata, and combines Box64 and Wine environment maps with per-app overrides. Overrides win and empty values are omitted. Unknown preset ids and unsupported versions produce clear errors. JVM tests load the repository JSON directly.

- Box64 usage and rc-file precedence: https://github.com/ptitSeb/box64/blob/main/docs/USAGE.md
- Box64 Wine guidance: https://github.com/ptitSeb/box64/blob/main/docs/WINE.md
- GameNative Box64 setting inventory: https://github.com/utkarshdalal/GameNative/blob/master/app/src/main/assets/box64_env_vars.json
- GameNative launcher env composition: https://github.com/utkarshdalal/GameNative/blob/master/app/src/main/java/com/winlator/xenvironment/components/BionicProgramLauncherComponent.java
- Winlator Box64 preset manager/default config: https://github.com/brunodev85/winlator-app/blob/main/app/src/main/java/com/winlator/box64/Box64PresetManager.java ; https://github.com/brunodev85/winlator-app/blob/main/app/src/main/assets/box64/default.box64rc
- DXVK docs: https://github.com/doitsujin/dxvk/wiki/Configuration ; https://github.com/doitsujin/dxvk/wiki/Driver-support
- VKD3D-Proton docs: https://github.com/HansKristian-Work/vkd3d-proton
- LodOS's Wine plan and measured Mali capability gaps: [S4-wine.md](S4-wine.md), [mali-g720-vk.md](mali-g720-vk.md)
