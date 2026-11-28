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
sha256sum hangover_11.16_debian13_trixie_arm64.tar        # must be b5493f59...e861a (verified, see below)
tar -tf hangover_11.16_debian13_trixie_arm64.tar | head -50   # layout verified, see below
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

- **Primary: Hangover 11.16 `debian13_trixie_arm64`.** It is the only prebuilt that targets our exact guest (Debian 13 arm64, glibc). It ships ARM64EC Wine and `libarm64ecfex.dll` (the FEX path from [S4-wine.md](S4-wine.md), decision D7). Licenses are LGPL-2.1 (Hangover) plus bundled components under their own licenses (FEX MIT, Box64 MIT); all GPL-3 compatible with notices kept. Its tar is 293 MB, above the 50 MB guideline for this task; it was downloaded and verified in T195 (see verified layout).
- **Fallback: Kron4ek Wine 11.22 amd64-wow64 (x86_64) + Debian trixie box64 0.3.4.** No ARM64EC. Reuses the T024 guest box64. Both pieces are MIT/LGPL.
- **Missing / caveats:**
  - No trixie arm64 FEX package exists. The FEX runtime must come from the Hangover tar, or we build FEX ourselves.
  - Hangover's `libarm64ecfex.dll` runs FEX JIT under proot; kernel/proot behaviour is untested (R5).
  - DXVK/VKD3D needs features the Mali ICD lacks (see [S4-wine.md](S4-wine.md), [mali-g720-vk.md](mali-g720-vk.md)). Assume WineD3D first.
  - Upstream does not publish an SHA256 in the release body; the digest comes from the GitHub release API asset `digest` field (`scripts/fetch-hangover.sh` checks it before extracting).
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

## verified layout

Checked 2026-11-28 by T195 (`scripts/fetch-hangover.sh`, output `build/hangover/MANIFEST.txt`, PC only, nothing executed).

- Asset: `hangover_11.16_debian13_trixie_arm64.tar`, 293 099 520 bytes, release `hangover-11.16`.
- sha256: `b5493f5903ab3c05f78bf4c03b06ac0005eb26f732437748c1592fefa45e861a`. Matches the GitHub release API `digest` field.
- Layout: a tar of 5 entries, not a prefix:
  - `hangover-wine_11.16~trixie_arm64.deb` (274 MB)
  - `hangover-libarm64ecfex_11.16_arm64.deb` (0.7 MB)
  - `hangover-libwow64fex_11.16_arm64.deb` (0.7 MB)
  - `hangover-wowbox64_11.16_arm64.deb` (0.9 MB)
  - `dxvk-v2.7.1.tar.gz` (16 MB)
- Unpacked with `dpkg-deb -x` into `build/hangover/root/`. Wine loader: `usr/bin/wine` (ELF 64-bit, ARM aarch64). FEX DLL: `usr/lib/wine/aarch64-windows/libarm64ecfex.dll`.
- `Depends:` (from `dpkg-deb -f`):
  - `hangover-wine`: libasound2t64 (>= 1.0.16), libavcodec61 (>= 7:7.1.5), libavformat61 (>= 7:7.1.5), libavutil59 (>= 7:7.1.5), libc6 (>= 2.38), libglib2.0-0t64 (>= 2.80.0), libgphoto2-6t64 (>= 2.5.10), libgphoto2-port12t64 (>= 2.5.10), libgstreamer-plugins-base1.0-0 (>= 1.18.0), libgstreamer1.0-0 (>= 1.14.0), libpulse0 (>= 0.99.1), libsane1 (>= 1.0.27), libudev1 (>= 183), libusb-1.0-0 (>= 2:1.0.21), libwayland-client0 (>= 1.23.0), libwayland-egl1 (>= 1.15.0), libx11-6, libxext6, libxkbcommon0 (>= 1.0.0), libxkbregistry0 (>= 1.0.0), libncurses6 | libncurses5 | libncurses, hangover-libarm64ecfex | fex-emu-wine, hangover-wowbox64
  - `hangover-libarm64ecfex`, `hangover-libwow64fex`, `hangover-wowbox64`: no Depends field
- Install still needs root in the guest (`apt install ./*.deb`), so it is left to the runner. Not run here.

## DXVK (T199)

Source: `dxvk-v2.7.1.tar.gz` inside the Hangover 11.16 tar (T195), extracted to `build/hangover/dxvk/` (untracked). Nothing from it was executed; only `file`/`objdump` read the DLLs. No own DXVK build (reuse-first, D33 unchanged).

PE machine per DLL (identical set for d3d8, d3d9, d3d10core, d3d11, dxgi):

| dir | PE format | PE machine | role in Hangover ARM64EC guest |
|---|---|---|---|
| `x64/` | PE32+ | x86-64 (0x8664) | system32; x86-64 apps run through FEX (`libarm64ecfex.dll`) |
| `x32/` | PE32 | i386 (0x14c) | syswow64; 32-bit apps run through `libwow64fex.dll` |
| `arm64ec/` | PE32+ | x86-64 (0x8664) | not used by `scripts/guest-hangover-dxvk.sh`; hybrid/ARM64EC metadata not checked |
| `aarch64/` | PE32+ | ARM64 (0xAA64) | not used; pure arm64 PE needs a native ARM64 Windows side, which Hangover does not provide |

Hangover's Wine ships `usr/lib/wine/aarch64-windows/` and `usr/lib/wine/i386-windows/` only (no `x86_64-windows/`). The x86-64 PE in `system32` is therefore run by FEX, which matches the `x64/` -> system32 mapping.

Guest install: `scripts/guest-hangover-dxvk.sh [WINEPREFIX]` (default `$HOME/.wine`).
- Copies `x64/*.dll` -> `<prefix>/drive_c/windows/system32/` and `x32/*.dll` -> `<prefix>/drive_c/windows/syswow64/`.
- Sets `HKCU\Software\Wine\DllOverrides` = `native` for d3d8, d3d9, d3d10core, d3d11, dxgi.
- `DRY_RUN=1` prints every cp/reg command and touches nothing. The prefix must already exist (run `wineboot` first).
- `DXVK_DIR` = directory holding `x64/` and `x32/`. Default is the PC path `build/hangover/dxvk/dxvk-v2.7.1`; in the guest, copy that directory and point `DXVK_DIR` at it.

Vulkan requirements: the tar has no README, so DXVK 2.7.1's exact Vulkan 1.3 feature list is not verified here. Check https://github.com/doitsujin/dxvk/wiki/Driver-support before the tablet test. Turnip has not been checked against it. The Mali-G720 gaps in [mali-g720-vk.md](mali-g720-vk.md) (missing robustness2, BCn) still apply to any DXVK version; the Turnip test (T196 onwards) decides whether this DXVK runs there.

## DXVK ARM64EC (T200)

Tool: `tools/pe-chpe.py` (stdlib, reads only). Marker = non-zero CHPEMetadataPointer (load config +0xC8) in PE32+ DLLs. Output of `python3 -I tools/pe-chpe.py` on the d3d8/d3d9/d3d10core/d3d11/dxgi DLLs:

```
dxvk-v2.7.1/x64/d3d8.dll machine=0x8664 chpe=0x0 arm64ec=no
dxvk-v2.7.1/x64/d3d9.dll machine=0x8664 chpe=0x0 arm64ec=no
dxvk-v2.7.1/x64/d3d10core.dll machine=0x8664 chpe=0x0 arm64ec=no
dxvk-v2.7.1/x64/d3d11.dll machine=0x8664 chpe=0x0 arm64ec=no
dxvk-v2.7.1/x64/dxgi.dll machine=0x8664 chpe=0x0 arm64ec=no
dxvk-v2.7.1/arm64ec/d3d8.dll machine=0x8664 chpe=0x1800f4f80 arm64ec=yes
dxvk-v2.7.1/arm64ec/d3d9.dll machine=0x8664 chpe=0x18029aed0 arm64ec=yes
dxvk-v2.7.1/arm64ec/d3d10core.dll machine=0x8664 chpe=0x180030fb0 arm64ec=yes
dxvk-v2.7.1/arm64ec/d3d11.dll machine=0x8664 chpe=0x1802f58c0 arm64ec=yes
dxvk-v2.7.1/arm64ec/dxgi.dll machine=0x8664 chpe=0x1801d2ab0 arm64ec=yes
dxvk-v2.7.1/aarch64/d3d8.dll machine=0xaa64 chpe=0x0 arm64ec=no
dxvk-v2.7.1/aarch64/d3d9.dll machine=0xaa64 chpe=0x0 arm64ec=no
dxvk-v2.7.1/aarch64/d3d10core.dll machine=0xaa64 chpe=0x0 arm64ec=no
dxvk-v2.7.1/aarch64/d3d11.dll machine=0xaa64 chpe=0x0 arm64ec=no
dxvk-v2.7.1/aarch64/dxgi.dll machine=0xaa64 chpe=0x0 arm64ec=no
dxvk-v2.7.1/x32/d3d8.dll machine=0x014c chpe=0x0 arm64ec=no
dxvk-v2.7.1/x32/d3d9.dll machine=0x014c chpe=0x0 arm64ec=no
dxvk-v2.7.1/x32/d3d10core.dll machine=0x014c chpe=0x0 arm64ec=no
dxvk-v2.7.1/x32/d3d11.dll machine=0x014c chpe=0x0 arm64ec=no
dxvk-v2.7.1/x32/dxgi.dll machine=0x014c chpe=0x0 arm64ec=no
```

Verdict: `arm64ec/` DLLs carry CHPE metadata (machine stays 0x8664 but `arm64ec=yes`), so they are real ARM64EC builds. `x64/` and `x32/` have no CHPE (`arm64ec=no`); `aarch64/` is pure ARM64 (0xaa64, `arm64ec=no`). T199's skip of `arm64ec/` on machine alone was wrong; the CHPE check is the correct test.

Install script: `scripts/guest-hangover-dxvk.sh` gains `DXVK_ARCH=x64|arm64ec`.
- Default: `arm64ec` when `$DXVK_DIR/arm64ec` exists, else `x64`. Reason: under Hangover ARM64EC the ARM64EC DXVK runs natively, without FEX JIT, so it is expected to be faster. Not measured yet; the tablet test decides.
- `x64` keeps the old behaviour (system32 from `x64/`). syswow64 always from `x32/`.
- `DRY_RUN=1` prints the header `# DXVK_DIR=... DXVK_ARCH=...` and the chosen cp paths.
- Not verified on a guest: the choice is untested at runtime. Hangover's ARM64EC loader behaviour for these DLLs is unconfirmed.

Accept: `orch/accept/T200.sh`.

## vkd3d-proton (T203)

Source: [HansKristian-Work/vkd3d-proton](https://github.com/HansKristian-Work/vkd3d-proton) release `v3.1`, asset `vkd3d-proton-3.1.tar.zst` (sha256 `b85ea8219b71093a3924913dd7aae6172333dc0c069983ed510816d67f02120b`, checked against the GitHub release API asset digest). Fetched by `scripts/fetch-hangover.sh` into `build/hangover/vkd3d/vkd3d-proton-3.1/` (untracked) and recorded in `build/hangover/MANIFEST.txt`. Nothing from it is executed on the PC.

License: **LGPL-2.1** (upstream project license; GPL-3-compatible, reuse-first). The release is used as-is — no own build and no patch.

No maintained ARM64EC build exists upstream (search: gh "vkd3d-proton arm64ec"). The upstream x86-64 PE is expected to run under Hangover FEX exactly like the DXVK x64 PE (T199); this is not verified on the tablet yet.

PE machine per DLL (`python3 -I tools/pe-chpe.py <dll>`):

| file | PE format | PE machine | CHPE / arm64ec |
|---|---|---|---|
| `x64/d3d12.dll` | PE32+ | x86-64 (0x8664) | chpe=0x0, arm64ec=no |
| `x64/d3d12core.dll` | PE32+ | x86-64 (0x8664) | chpe=0x0, arm64ec=no |
| `x86/d3d12.dll` | PE32 | i386 (0x014c) | chpe=0x0, arm64ec=no |
| `x86/d3d12core.dll` | PE32 | i386 (0x014c) | chpe=0x0, arm64ec=no |

```
vkd3d-proton-3.1/x64/d3d12.dll machine=0x8664 chpe=0x0 arm64ec=no
vkd3d-proton-3.1/x64/d3d12core.dll machine=0x8664 chpe=0x0 arm64ec=no
vkd3d-proton-3.1/x86/d3d12.dll machine=0x014c chpe=0x0 arm64ec=no
vkd3d-proton-3.1/x86/d3d12core.dll machine=0x014c chpe=0x0 arm64ec=no
```

Verdict: plain x86-64 / i386 PE, no ARM64EC metadata, so D3D12 goes through FEX (`libarm64ecfex.dll`) / wow64 FEX. `d3d12core.dll` is required next to `d3d12.dll` (vkd3d-proton splits the core out since 2.x).

Guest install: `VKD3D=1 scripts/guest-hangover-dxvk.sh [WINEPREFIX]` (default off).
- Copies `x64/d3d12.dll` + `x64/d3d12core.dll` -> `<prefix>/drive_c/windows/system32/` and `x86/*` -> `<prefix>/drive_c/windows/syswow64/`.
- Sets `HKCU\Software\Wine\DllOverrides` = `native` for d3d12 and d3d12core.
- `VKD3D_DIR` = directory holding `x64/` and `x86/` (default the PC path above); copy it to the guest first.
- `DRY_RUN=1` prints `VKD3D_COPY <src> -> <dst>` for each planned copy and touches nothing.

Accept: `orch/accept/T203.sh`.
