# S4: prebuilt Wine ARM64EC / Hangover + FEX / box64 for a Debian 13 (trixie) arm64 glibc guest

Scope: find installable prebuilt artifacts for the proot guest (Debian trixie arm64, glibc) before building anything. Checked 2026-11-28 via `gh api` (repo metadata, release assets) and packages.debian.org. Asset sizes come from the API; no large archive was downloaded. Builds from source are a last resort. Context: [S4-wine.md](S4-wine.md) (ARM64EC+FEX long-term, box64 fallback), [S4-box64.md](S4-box64.md), [reuse-2026-11.md](reuse-2026-11.md).

## candidates

| repo / source | license (GitHub) | last push | artifacts (size) | glibc / trixie arm64? |
|---|---|---|---|---|
| [AndreRH/hangover](https://github.com/AndreRH/hangover) (release hangover-11.16, 2026-08-30) | LGPL-2.1 | 2026-08-30 | `hangover_11.16_debian13_trixie_arm64.tar` (293 MB); `hangover_11.16_debian12_bookworm_arm64.tar` (293 MB); `hangover_11.16_dlls.tar` (30 MB); ubuntu 22.04/24.04/25.10/26.04 tars (~305 MB) | **yes**: built for Debian 13 arm64 (glibc). Bundles ARM64EC Wine, `libarm64ecfex.dll` (FEX, upstream PE build), Box64 v0.4.4 for i386. Release notes: FEX 2608, Box64 v0.4.4, llvm-mingw, wine-mono |
| [FEX-Emu/FEX](https://github.com/FEX-Emu/FEX) (tag FEX-2611.1, 2026-11-11) | MIT | 2026-11-27 | no release assets (source only) | source; not packaged in Debian trixie (no `fex-emu` package found on packages.debian.org/trixie) |
| [ptitSeb/box64](https://github.com/ptitSeb/box64) (tag v0.4.4, 2026-08-02) | MIT | 2026-11-28 | release assets are x86 library bundles only (`box64-bundle-x86-libs/pkgs`), no arm64 binary | source only; Debian trixie arm64 ships **box64 0.3.4+dfsg-1** (`pool/main/b/box64/box64_0.3.4+dfsg-1_arm64.deb`, already used in T024) |
| [Kron4ek/Wine-Builds](https://github.com/Kron4ek/Wine-Builds) (tag 11.22, 2026-11-14) | MIT (scripts); Wine LGPL-2.1+ | 2026-11-25 | `wine-11.22-amd64-wow64.tar.xz` (98 MB), `wine-11.22-amd64.tar.xz` (101 MB), staging/tkg variants; `proton-11.0-3-amd64-wow64.tar.xz` | **x86_64** Wine (needs box64 in guest); glibc. Not ARM64EC |
| [GameNative/proton-wine](https://github.com/GameNative/proton-wine) (tag proton-11.0-3-20261127) | NOASSERTION (GitHub API; upstream Wine LGPL) | 2026-11-27 | `proton-11.0-3-arm64ec.wcp` (99 MB), `proton-wine-11.0-3-arm64ec.wcp.xz` (90 MB), x86_64 variants | **no**: `.wcp` packages are Android/Winlator (Bionic) bundles. Reject for glibc (per [S4-wine.md](S4-wine.md) and [reuse-2026-11.md](reuse-2026-11.md)) |
| [lacamar/wine-arm64ec-rpm](https://github.com/lacamar/wine-arm64ec-rpm) (tag arch-repo, 2026-10-09) | GPL-2.0 | 2026-11-27 | Arch-style packages `wine-git-11.21...-aarch64.pkg.tar.xz`, `fex-emu-wine-git-2610...-aarch64.pkg.tar.xz`, `wine-dxvk-*`, `wine-vkd3d-proton-git-*` | **glibc aarch64, but Arch-packaged** (pacman `.pkg.tar.xz`, not Debian). Usable as a reference build recipe (RPM/Arch scripts) and as a second ARM64EC+FEX pairing; not installable with apt on trixie without repacking |
| [tur-dists/hangover-libarm64ecfex](https://github.com/tur-dists/hangover-libarm64ecfex) (10.0-1, 2026-04-12) | none on GitHub | 2026-04-12 | `hangover-libarm64ecfex_10.0-1_aarch64.deb` (0.8 MB) | **no**: Termux/Android-targeted `.deb` (Bionic). Reject |
| [mgriepentrog/wine-arm64ec](https://github.com/mgriepentrog/wine-arm64ec) | MIT | 2025-05-28 | source only, stale (>18 months) | source only; reject as stale |

Debian trixie arm64 apt metadata (packages.debian.org): `box64` 0.3.4+dfsg-1 present; `fex-emu` not packaged; Wine in trixie is 10.0 (x86_64/i386 Unix side, no ARM64EC).

## recipe

Primary: Hangover 11.16, Debian 13 arm64 tar. Run inside the trixie arm64 proot guest. Download and unpack in a fresh directory (untrusted archive). Check contents before installing.

```sh
# in the guest, as the normal (non-root) guest user
mkdir -p "$HOME/dl/hangover" && cd "$HOME/dl/hangover"
curl -fLO https://github.com/AndreRH/hangover/releases/download/hangover-11.16/hangover_11.16_debian13_trixie_arm64.tar
sha256sum hangover_11.16_debian13_trixie_arm64.tar        # compare with the release digest before use (not recorded here yet)
tar -tf hangover_11.16_debian13_trixie_arm64.tar | head -50   # inspect layout first (not yet verified)
tar -xf hangover_11.16_debian13_trixie_arm64.tar
```

Install of the extracted `.deb` (upstream README: `sudo apt install ./hangover*.deb`) needs root in the guest; the guest install is done by the LodOS runner, not by the agent. If the tar holds a `.deb`, use it. If it holds a plain prefix, install to a guest-private path such as `/opt/lodos-hangover` and export `PATH`, `WINEPREFIX`, `HODLL64` as below.

Runtime settings from upstream README:

```sh
export WINEPREFIX="$HOME/.wine-hades"
export WINEDEBUG=-all
# default 64-bit path is libarm64ecfex.dll (FEX, ARM64EC); to force it explicitly:
export HODLL64=libarm64ecfex.dll
wine wineboot -u        # upstream notes: wine-mono auto-download is broken; run once with
WINEDEBUG=wininet wine wineboot -u
wine "$GAME_DIR/x64/Hades.exe"   # GAME_DIR = owner's own Steam/GOG copy, staged by user
```

Checks to run before claiming it works (for the S4 spike, not done here): `uname -m` = aarch64; `ldd --version` glibc matches trixie; `wine --version`; `ls $(dirname $(which wine))/../lib*/wine/aarch64-windows/libarm64ecfex.dll` (path per upstream COMPILE.md: `/usr/local/lib/wine/aarch64-windows/`); `vulkaninfo --summary` (Mali ICD gaps per [mali-g720-vk.md](mali-g720-vk.md)).

Fallback: Kron4ek Wine 11.22 x86_64 WoW64 under Box64 (the already-verified T024 guest path). No ARM64EC needed.

```sh
mkdir -p "$HOME/dl/wine" && cd "$HOME/dl/wine"
curl -fLO https://github.com/Kron4ek/Wine-Builds/releases/download/11.22/wine-11.22-amd64-wow64.tar.xz
curl -fLO https://github.com/Kron4ek/Wine-Builds/releases/download/11.22/sha256sums.txt
grep 'wine-11.22-amd64-wow64.tar.xz' sha256sums.txt | sha256sum -c -
mkdir -p /opt/wine-x86_64 && tar -xJf wine-11.22-amd64-wow64.tar.xz -C /opt/wine-x86_64 --strip-components=1
# guest box64 (trixie arm64 apt, 0.3.4): apt-get install -y box64
export WINEPREFIX="$HOME/.wine-hades" WINEDEBUG=-all BOX64_LOG=0
box64 /opt/wine-x86_64/bin/wine64 wineboot -u
box64 /opt/wine-x86_64/bin/wine64 "$GAME_DIR/x64/Hades.exe"
```

Use `BOX64_LOG=0` (box64 log output breaks wide stdout, see T024). Upgrading to Box64 v0.4.4 needs a source build (tag v0.4.4, commit 37d37a761818438e6cd43fdf5cdbb010d62ec436); this was not tested.

## verdict

- **Primary: Hangover 11.16 `debian13_trixie_arm64`.** It is the only prebuilt that targets our exact guest (Debian 13 arm64, glibc). It ships ARM64EC Wine and `libarm64ecfex.dll` (the FEX path from [S4-wine.md](S4-wine.md), decision D7). Licenses are LGPL-2.1 (Hangover) plus bundled components under their own licenses (FEX MIT, Box64 MIT); all GPL-3 compatible with notices kept. Its tar is 293 MB, above the 50 MB guideline for this task, so it was not downloaded.
- **Fallback: Kron4ek Wine 11.22 amd64-wow64 (x86_64) + Debian trixie box64 0.3.4.** No ARM64EC. Reuses the T024 guest box64. Both pieces are MIT/LGPL.
- **Missing / caveats:**
  - Hangover tar contents not yet inspected (layout, whether it is a `.deb` or a prefix, and the exact `Depends:` list). The recipe marks these as unverified.
  - No trixie arm64 FEX package exists. The FEX runtime must come from the Hangover tar, or we build FEX ourselves.
  - Hangover's `libarm64ecfex.dll` runs FEX JIT under proot; kernel/proot behaviour is untested (R5).
  - DXVK/VKD3D needs features the Mali ICD lacks (see [S4-wine.md](S4-wine.md), [mali-g720-vk.md](mali-g720-vk.md)). Assume WineD3D first.
  - Upstream does not publish an SHA256 in the release body; verify the digest from the tar itself before extracting.
  - Wine (and Hangover's ARM64EC Wine) needs `wine-mono`/`wine-gecko`; Hangover says the auto-download is broken, so `WINEDEBUG=wininet wine wineboot -u` is needed.
- **Not picked:** GameNative/proton-wine (Bionic `.wcp`), tur-dists/hangover-libarm64ecfex (Termux deb), lacamar/wine-arm64ec-rpm (Arch packages, usable as a build reference only), mgriepentrog/wine-arm64ec (stale since 2025-05).

## searched

Queries and results (`gh search repos`, sorted by update):
- `hangover`: mostly unrelated repos; relevant: AndreRH/hangover (LGPL-2.1, pushed 2026-08-30), tur-dists/hangover-wine (stale 2026-04), sam0rr/hangover-wine-easy-install (stale 2025-07, no license).
- `"wine arm64ec"`: lacamar/wine-arm64ec-rpm (GPL-2.0), fourlexboehm/neutron (LGPL-2.1, macOS, rejected), mgriepentrog/wine-arm64ec (MIT, stale), buberlo/madeira-anyps5 (research prototype, iPad, "other" license, rejected).
- `libarm64ecfex`: tur-dists/hangover-libarm64ecfex (Termux deb, rejected).
- `box64 wow64`: no repos returned. `box64 wine`: only unrelated results.
- `"wine arm64 wow64"`: no relevant hits.
- `FEX-Emu`: FEX-Emu/FEX (MIT, source), pkgforge-dev/FEX-Emu-AppImage (AppImage, not glibc-Debian packaging; not checked further), gamextra4u/FEXDroid (Android, rejected).
- Debian trixie: `box64` 0.3.4+dfsg-1 arm64 (present); `fex-emu` and Wine ARM64EC not packaged; `wine` 10.0 (x86_64).
- Upstream confirmed via `gh api`: FEX-Emu/FEX, ptitSeb/box64, Kron4ek/Wine-Builds, GameNative/proton-wine, lacamar/wine-arm64ec-rpm, mgriepentrog/wine-arm64ec, tur-dists/hangover-libarm64ecfex, AndreRH/hangover.
