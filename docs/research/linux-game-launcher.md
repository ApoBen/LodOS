# Linux game launcher research: Debian arm64 + Box64/Wine

Checked 2026-12-03 for Debian trixie arm64. The launchers are UI/orchestration candidates; their bundled Wine runners target x86_64 and are not a substitute for LodOS's ARM64 Box64 wrapper.

| Launcher | Debian trixie arm64 / release availability | Custom Wine wrapper | GOG offline installer / existing directory | Touch/UI | License | Latest upstream release |
|---|---|---|---|---|---|---|
| **Heroic Games Launcher** | No trixie package found in Debian package search; upstream v2.22.4 publishes an official `linux-arm64.deb` and `linux-arm64.AppImage`. | Linux supports custom Wine compatibility tools. Register a runner folder with `bin/wine` pointing to a wrapper script; configure it per game in Wine settings. | GOG account library supports **Install → Import Game** to register an existing install directory. For an offline installer, run the installer with the selected Wine runner, then import the resulting game directory from the GOG library. | Electron UI; less naturally touch-oriented than GTK/libadwaita, but a usable arm64 packaged desktop app. | GPL-3.0 | v2.22.4, 2026-10-15 |
| **Lutris** | Debian trixie has `lutris` 0.5.19-2 for arm64 (`all` Python package). Upstream v0.5.23 release has an architecture-independent `.deb`; its AppImage is x86_64 only. | Wine runner setting has a “Custom Wine executable” field (`custom_wine_path`); point it to a wrapper executable for a game entry. | Generic locally installed game entry can target `Hades.exe` in an existing directory. Run an offline installer as a Wine game/install task; no dedicated GOG store import is needed. | GTK3; desktop-oriented controls, less touch-friendly than libadwaita. | GPL-3.0 | v0.5.23, 2026-11-26 |
| **Bottles** | No Debian package found; official Flathub listing currently reports **x86_64 only**, so it is unavailable as an arm64 host app despite the Flatpak distribution. | Its runners are managed as Bottle components; can add/manage runner versions, but not a straightforward generic `box64 wine` executable field. The Flatpak architecture is already a blocker. | Supports running an installer in a Bottle and adding/running an executable; no GOG library import flow. Existing directory needs to be exposed to the sandbox and executable selected. | GTK4/libadwaita; best touch fit among these projects. | GPL-3.0 | 67.7, 2026-11-17 |
| **Arm64-first search** | `gh search repos "box64 launcher" --sort updated` returned no repositories. No additional qualifying arm64-first launcher found in this search. | — | — | — | — | — |

## Decision

VERDICT=Heroic

Heroic wins for this target because its official Linux arm64 `.deb` exists and its GOG integration can import an already installed Hades directory while associating the game with the GOG library entry. Lutris is a viable generic fallback and has a convenient custom executable field, but the current Debian package and upstream `.deb` are architecture-independent application packages, not a dedicated native arm64 upstream build. Bottles has a touch-friendly UI but Flathub currently publishes only x86_64, and its Wine runner model is less direct for the custom Box64 launcher.

RUNNER=Heroic Linux custom Wine compatibility tool directory: create <runner>/bin/wine as an executable wrapper script; select that custom tool for the Hades entry (Wine settings). The wrapper exports BOX64_NOBANNER=1, BOX64_LOG=0, BOX64_DYNAREC=1, BOX64_LD_LIBRARY_PATH=/opt/x64root/usr/lib/x86_64-linux-gnu:/opt/x64root/lib/x86_64-linux-gnu:/usr/x86_64-linux-gnu/lib, BOX64_PATH=/opt/x64root/usr/bin:/opt/x64root/bin, then execs box64 <glibc-Wine>/bin/wine "$@". Preserve Heroic-provided WINEPREFIX and other per-game variables. Set VK_ICD_FILENAMES to the vk-bridge ICD JSON and its library path in the per-game launch environment (D48); do not inherit PanVK.

This wrapper arrangement adapts Heroic's documented custom Wine tool support to our existing Box64 setup. The checked-in Box64 paths and safe logging defaults come from [S4-box64.md](S4-box64.md); [gamenative-reuse.md](gamenative-reuse.md) specifies Xwayland display setup and vk-bridge selection. The exact glibc Wine path and vk-bridge ICD path are determined by the guest/game runtime layout at integration time.

IMPORT=Log into the GOG account that owns Hades, open its library entry, choose Install → Import Game, and select the existing Hades install directory. For a standalone GOG offline installer, run its setup executable with the custom Wine tool and target the Hades install directory; then use Import Game on the GOG library entry if available. No game files are included with LodOS.

## T415

DRYRUN_OK=1 FILES=/usr/local/bin/lodos-wine-run,/opt/lodos-box64-wine/bin/wine,/usr/share/applications/lodos-gamemode.desktop,/usr/share/applications/lodos-hades.desktop,/var/lib/lodos/gamemode-setup-v1,/tmp/lodos-gamemode/heroic.deb

The setup writes the Hades desktop entry for `$HADES_EXE`. Register `/opt/lodos-box64-wine` as Heroic's custom Wine compatibility tool. The wrapper uses T409's `/usr/local/bin/box64` and `/opt/wine/bin/wine`, sets the x86_64 library search paths and selects `/usr/share/vulkan/icd.d/lodos_icd.json` with `LODOS_VK_SOCK=@lodos-vk-g`; `LODOS_MANGOHUD=1` enables MangoHud. Desktop-only dry-run and throwaway-rootfs setup were exercised on the amd64 PC; apt was skipped because the fixture had no Debian arm64 architecture metadata. `shellcheck` was unavailable on the PC.

SEARCHED=gh api repos/lutris/lutris, repos/bottlesdevs/Bottles, repos/Heroic-Games-Launcher/HeroicGamesLauncher; gh search repos "box64 launcher" --sort updated; gh api releases/latest and release assets for each; apt-cache policy lutris bottles heroic (local apt lists had no candidates); packages.debian.org arm64 package search; Flathub Bottles listing/manifest; upstream install, Wine runner and game-import documentation.

## Sources

- [Debian trixie arm64 Lutris package](https://packages.debian.org/trixie/lutris)
- [Lutris v0.5.23 release](https://github.com/lutris/lutris/releases/tag/v0.5.23), [custom Wine executable setting](https://github.com/lutris/lutris/blob/master/lutris/runners/wine.py)
- [Bottles releases](https://github.com/bottlesdevs/Bottles/releases), [Bottles installation documentation](https://docs.usebottles.com/getting-started/installation)
- [Bottles Flathub architecture listing](https://flathub.org/en/apps/com.usebottles.bottles)
- [Heroic v2.22.4 release assets](https://github.com/Heroic-Games-Launcher/HeroicGamesLauncher/releases/tag/v2.22.4), [Heroic README (import installed game)](https://github.com/Heroic-Games-Launcher/HeroicGamesLauncher#readme), [Heroic Linux custom Wine implementation](https://github.com/Heroic-Games-Launcher/HeroicGamesLauncher/blob/main/src/backend/utils/compatibility_layers.ts)

