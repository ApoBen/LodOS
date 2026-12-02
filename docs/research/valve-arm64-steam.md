# Valve ARM64 Steam and Android project (T354)

Checked 2026-12-02. This is a desk-research comparison; nothing was installed into a LodOS rootfs.

## Findings

### Project identified

The project matching the video’s Android + native ARM64 Steam + FEX + gamescope description is [DroidDeck](https://github.com/Droid-Deck/DroidDeck) (GPL-3.0; GitHub API on 2026-12-02: 23,083 stars, last push `2026-12-02T15:48:08Z`). Its README says Android 9+, no root, Steam Gaming Mode, Linux desktop, and roughly 3 GB free for runtime plus 1.1 GB for desktop/emulators. Its 0.3.0 release notes report Steam startup falling from about 31 s to 6 s; that is a project-reported result, not a portable benchmark. I found no primary project source for a general “1 GB game becomes 10 GB” rule: game payloads remain game-dependent and that claim should not be used for capacity planning.

The architecture is an Android app/launcher plus a downloaded Linux ARM64 userland, started with proot; the app handles Android integration and launches a Wayland/gamescope Steam session. The project documents its own outside-proot spawner for nested Flatpak/bwrap cases. The active client is Valve’s native `linuxarm64` Steam build. DroidDeck’s developer note says Valve publishes it on Steam Deck stable/public-beta channels but does not support that client as a general ARM64 Linux release. The official client is proprietary and downloaded per user; do not bundle or redistribute its files. Proton is a separate compatibility tool, not the native Steam client.

The official DroidDeck README currently recommends Adreno 730+ (and 8xx), says Adreno 6xx/Mali/Xclipse/PowerVR are experimental, and calls Adreno 710 unsupported. Its GPU path uses Turnip (Mesa freedreno) builds for Android and glibc Linux. The Linux graphics path relies on KGSL/Turnip and DroidDeck’s platform/runtime integration; this is not evidence that LodOS’s Mali PanVK ICD can use the same Android/Turnip integration. The limitation is project support and tested driver/device coverage, not ARM64 CPU architecture. A separate [DroidDeck-Mali fork](https://github.com/jdmg28/DroidDeck-Mali) (GPL-3.0; GitHub API: 34 stars, last push `2026-11-17T13:02:49Z`) advertises Mali-G615 support with PanVK-kbase, but is explicitly experimental and small; it is a research lead, not a reason to replace LodOS’s Mali stack.

Valve’s ARM64 Steam client is present as Steam Deck channel manifests (`steam_client_steamdeck_publicbeta_linuxarm64` and `steam_client_steamdeck_stable_linuxarm64`) according to DroidDeck’s manifest inspection. That makes the artifacts fetchable through Steam’s distribution infrastructure, not open source or freely mirrorable. The Steam Subscriber Agreement grants user access to Steam content; it is not a redistribution license. Keep the client user-downloaded and respect Valve’s terms. For ARM64 Windows games, Valve publishes Proton ARM64 builds through the [official Proton repository/releases](https://github.com/ValveSoftware/Proton/releases); recent Proton 11 beta notes list ARM64EC support and bundled FEX. Proton’s repository is a collection of components with multiple licenses (GitHub API reports `NOASSERTION`); follow each component’s license and do not assume the whole binary bundle has one permissive redistribution license. [FEX](https://github.com/FEX-Emu/FEX) is MIT-licensed source for x86/x86-64 emulation on Linux ARM64. Valve’s Steam-delivered FEX/runtime binaries remain Steam-distributed artifacts; the FEX source license alone does not grant rights to mirror Valve’s binary depot.

Debian 13 arm64 is a plausible base for native Linux ARM64 client binaries (glibc 2.41), and LodOS already has Debian 13 arm64. This is ABI plausibility, not a verified Steam installation. Valve’s Steam Runtime/pressure-vessel may expect bwrap plus unprivileged user and mount namespaces. LodOS runs inside proot, where those namespace operations are unavailable; [the local Flatpak/proot spike](flatpak-proot.md) showed that a nested proot shim can hang on fork because of nested ptrace. DroidDeck addresses this class of problem with an Android-side spawner/sibling proot arrangement and client-specific runtime shims. Native client launch without the container does not prove every Steam Runtime app/tool works under LodOS.

`gamescope` supports a nested Wayland backend as well as the embedded DRM session. Therefore it is technically plausible to nest it as a Wayland client of LodOS’s `lodos-wl`/phoc session, provided gamescope’s Vulkan renderer can initialize through the guest ICD and the parent compositor can present it. This is not yet demonstrated on PanVK-kbase. It will add another compositor and Vulkan work; the simpler LodOS game-mode path presents directly to `lodos-wl` (D35), so gamescope should be an optional spike. Valve’s upstream documentation describes nested operation on a Wayland/X11 desktop and exposes a Wayland backend; it does not promise compatibility with LodOS or PanVK.

Lepton is Valve’s Android compatibility/container layer for Android apps on SteamOS/Steam Frame. It is independent of Proton (Windows compatibility) and FEX (x86 translation), and is not required to run native Steam ARM64 or Linux games. DroidDeck is not simply “Lepton”: it runs Android as the host and a Linux userspace as a guest.

### Stack comparison

| Layer | LodOS now | DroidDeck / Valve path | Implication |
|---|---|---|---|
| ARM64 host | Debian 13 glibc guest under proot | Android host, ARM64 Linux userland/proot | Reuse architecture lessons, not app integration wholesale. |
| Windows games | Hangover ARM64EC + FEX, DXVK; Box64 fallback | Valve ARM64 Proton + FEX, DXVK/vkd3d-proton | Partial candidate after real client/runtime feasibility; overlaps existing Hangover path. |
| Mali Vulkan | PanVK-kbase + Zink, D30 | Mainline DroidDeck targets Adreno/Turnip; Mali fork experiments with PanVK-kbase | Keep LodOS PanVK path; do not import Turnip assumptions. |
| Compositor | Direct game presentation to lodos-wl; phoc optional | gamescope nested/embedded | Skip as a default layer; prototype nested Wayland only if Big Picture/UI needs it. |
| Android apps | None in current game path | Lepton on Valve SteamOS; unrelated to DroidDeck’s Linux guest | Skip Lepton for LodOS Linux/Windows games. |

## Reuse verdict

- **DroidDeck project — partial.** Reuse its documented launch, runtime-spawner, Steam manifest, and failure-mode research as design references. Do not transplant Android UI/runtime wholesale; LodOS has its own launcher, Debian guest, and graphics stack. GPL-3.0 is compatible with project policy, subject to component notices.
- **Valve ARM64 Steam — partial.** Feasible as an opt-in user-downloaded client experiment, not a bundled dependency. Verify current manifest availability, Steam account login, update path, native client on Debian 13, and no-container mode first. Valve does not claim general ARM64 Linux support.
- **Valve Proton ARM64 + FEX — partial.** Officially published ARM64 Proton artifacts and FEX support make this a candidate comparison against Hangover ARM64EC. Prototype only after client/runtime works; retain existing Hangover as the known LodOS path. Check license notices per component and do not redistribute Steam depot binaries.
- **gamescope — partial.** Upstream nested Wayland backend exists, but PanVK and LodOS parent presentation remain unverified. Keep optional; direct presentation stays the lower-complexity game mode.
- **Lepton — skip.** It solves Android app compatibility on Valve’s Linux platform, outside LodOS’s current native Linux/Windows game goal.
- **Turnip/Adreno plumbing — skip for Mali.** LodOS targets Mali-G720 with PanVK-kbase. DroidDeck’s primary Adreno driver path is not an alternative to that stack. Treat the small Mali fork as a test reference only.

## Tasks

1. Add an isolated client feasibility spike under `scripts/spike-steam-arm64.sh` and `docs/research/steam-arm64-spike.md`: fetch the user’s selected official Steam Deck ARM64 channel into a disposable rootfs, record manifest/build ID and license notices, try launch on Debian 13 arm64 under the existing proot, and capture each failure/success without touching shared rootfs. Explicitly test the pressure-vessel/userns path and the plain native client path.
2. If the client reaches sign-in, prototype a `lodos-steam.target` / launcher entry in `systemd/` and `scripts/` that starts Steam without requiring nested bwrap. Record storage by measured component (client, runtime, shader/cache, game content); do not encode the unverified 10 GB claim as a requirement.
3. Build an optional gamescope nested-Wayland spike under `scripts/spike-gamescope-nested.sh` and `docs/research/gamescope-panvk.md`: launch a harmless test client as a Wayland child of the existing session, record gamescope backend and ICD logs, and verify parent presentation on PanVK-kbase. Keep it out of the default direct-to-lodos-wl path unless this passes.
4. Compare one small Windows title on the existing Hangover ARM64EC path and Valve ARM64 Proton/FEX in `docs/research/arm64-windows-game-matrix.md`; record compatibility, startup, GPU, memory, and disk use. This is a measured comparison before changing D33 or packaging any runtime.
