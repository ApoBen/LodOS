# Rootfs Size Analysis and Slimming (`T450`)

## Summary: Minimum Practical Footprint

- **Phone app rootfs (`files/rootfs`, `T452`, `scripts/phone-rootfs-slim.sh`):** `2771 MB` -> **`1871 MB`** in place (**32.5% cut**) via `scripts/rootfs-slim.sh --in-place /` inside the guest. GPU drivers (`/opt/lodos-gpu` PanVK, `/opt/mesa-lodos`, `/opt/wlr-lodos`) kept; desktop smoke `PHONE_SMOKE_OK=1` (phoc+phosh alive, nautilus and gnome-text-editor map a toplevel, `apt-get -s install hello` ok). Log: `orch/logs/T452-phone-slim.out`.

- **Android APK:** ~18 MB (includes `liblodos_rootfs.so`, which already supports `.tar.gz`, `.tar.xz`, and `.tar.zst` via `native/lodos-rootfs/src/lib.rs`).
- **PC guest rootfs (`build/pc-rootfs`) slimmed via `scripts/rootfs-slim.sh`:**
  - **Before:** `6755 MB` extracted (includes dev/cross toolchains, Flatpak runtime test data, apt caches/lists, full docs/man/locales).
  - **After (full desktop + all apps preserved):** **`2010 MB`** extracted (**70.2% cut**), **`507 MB`** compressed download (`zstd -19 --long`).
- **Minimum desktop + browser + GameNative-ready rootfs tiers (measured on the slimmed `trixie` tree):**
  - **Phone app-parity tier (keeps Phosh, Nautilus, Text Editor, Settings, Terminal, Firefox ESR, Xwayland, Python3; purges LibreOffice, Weston, Papers, Loupe, File-Roller):** **`1594 MB`** extracted.
  - **Single-browser tier (also removes Epiphany/WebKitGTK, keeping Firefox ESR):** **`1464 MB`** extracted.
  - **Mali/Adreno projection (replacing Debian `mesa-libgallium` + `libllvm19` + `libz3-4` = ~195 MB with `/opt/mesa-lodos` built with `-Dllvm=disabled -Dgallium-drivers=zink`):** **~1269 MB** extracted (~320–360 MB `.tar.zst`), or **~1100 MB** if using Epiphany (~130 MB) instead of Firefox ESR (~301 MB).
  - **GameNative / Box64+Wine path:** adds `box64`, Wine, DXVK, and minimal libs (`libnss3`, `libgtk-3-0`, `libgbm1`, `libasound2` per `scripts/guest-gamemode-setup.sh`), without requiring guest compilers or `-dev` packages.

---

## How Rootfs Is Built, Packaged, and Verified

1. **Base fetch (`scripts/fetch-rootfs.sh`):** Downloads Debian 13 (`trixie`) `arm64`/`amd64` tarballs from `images.linuxcontainers.org` (or Docker Hub fallback) into `build/rootfs/debian-trixie-<arch>.tar.xz`.
2. **Release packaging (`scripts/make-rootfs-release.sh`, `docs/research/P1-rootfs-release.md`):** Repacks deterministic tarballs (`debian-trixie-<arch>[-lite].tar.gz` via `gzip -n -9`) and writes `rootfs-manifest.json`. The `--variant lite` path already strips `usr/share/{doc,man,info}`, non-`en`/`C` locales, apt caches/lists, and writes `/etc/dpkg/dpkg.cfg.d/01-lodos-lite` (reducing base arm64 `.tar.gz` from 138.7 MB to 76.5 MB).
3. **Android installer (`android/app/src/main/java/org/lodos/app/setup/HttpRootfsRepo.kt`, `RootfsSpace.kt`, `RootfsManifestParseTest.kt`):** Reads `android/app/src/main/assets/rootfs-manifest.json`, selects `<arch>-lite` or `<arch>` via `LiteMode`, verifies HTTPS + 64-hex SHA-256, checks free space (`4x` archive size multiplier), and extracts with `native/lodos-rootfs` (`zstd = "0.13"` already enabled).
4. **Why phone `files/rootfs` reached 2362 MB:** `ProbeActivity.kt` (`desktopPackagesScript()`, `DESKTOP_APPS_SCRIPT`) installs Phosh + GNOME apps + `locales` (`tr_TR.UTF-8`) without `localepurge` or `man`/`help` stripping, and on-device Mesa builds (`scripts/phone-mesa-egl-build.sh`) install `build-essential`, `meson`, `ninja-build`, `glslang-tools`, `libvulkan-dev`, etc. alongside Debian's `mesa-libgallium` + `libllvm19`.

---

## Top Space Consumers in `build/pc-rootfs` (Before Slimming)

Measured by directory and `dpkg-query -Wf '${Installed-Size}\t${Package}\n'`:

| Category / Consumer | Measured Size | Notes |
| --- | --- | --- |
| `/root/.local/share/flatpak` | ~2300 MB | `org.freedesktop.Platform//24.08` leftover from `T406` spike (`scripts/flatpak-run-test.sh`) |
| `-dev` / `-dbg` / compilers / cross tools (`llvm-19-dev`, `libclang-19-dev`, `gcc-14-*`, `g++-14-*`, `libvulkan-dev`, `git`, `meson`, `ninja-build`, `spirv-tools`, `glslang-tools`, etc.) | ~1740 MB | Installed for on-guest Mesa/wlroots/PanVK builds (`1536 MB` direct + `31 MB` `:arm64` cross + `173 MB` autoremove orphans) |
| `/usr/share/{locale,doc,man,help,i18n}` | ~465 MB | `locale` 306 MB, `doc` 98 MB, `help` 25 MB, `man` 19 MB, `i18n` 17 MB |
| `/var/lib/apt/lists` + `/var/cache/apt` | ~287 MB | `apt/lists` 151 MB (`amd64` + `arm64` indices) + `cache/apt` 136 MB |
| `firefox-esr` | 294 MB (`301524 KB`) | Browser (kept) |
| `libreoffice-{core,common,writer,gtk3,style-colibre,uiconfig-writer}` | ~250 MB | Office suite (`pc-guest.sh` only; absent from phone `ProbeActivity.kt`) |
| `libllvm19` + `mesa-libgallium` + `libz3-4` | ~191 MB | Required on PC by `libegl-mesa0`/`phoc`; redundant on phone when `/opt/mesa-lodos` is used |
| `libwebkitgtk-6.0-4` + `libjavascriptcoregtk-6.0-1` + `epiphany-browser*` | ~137 MB | Secondary browser (`epiphany-browser`) |

---

## Removal Table (Measured on `build/pc-rootfs` Copy)

| Step | What Was Removed / Configured | Measured Before -> After | MB Saved | Risk & Impact |
| --- | --- | --- | --- | --- |
| `-dev`, `-dbg`, build tools, cross-compilers, `vim*`, `git`, `flatpak` | Purged `*-dev`, `*-dbg`, `*-cross`, `build-essential`, `gcc*`/`g++*`/`cpp*`, `binutils*`, `llvm-19*` (kept `libllvm19`), `clang*`, `meson`, `ninja-build`, `git`, `vim*`, `flatpak` | 6739 -> 5203 MB | **1536 MB** | **Low:** Breaks in-guest C/C++ compilation; desktop apps & GameNative runtime unaffected. |
| Foreign-arch (`arm64` on `amd64`) libs | Purged `*:arm64` cross-build packages (`libc6:arm64`, `libdrm-*:arm64`, etc.) and `dpkg --remove-architecture arm64` | 5203 -> 5172 MB | **31 MB** | **Low:** Only cross-compile artifacts on `amd64` PC rootfs; skipped on native `arm64` rootfs. |
| Orphan packages | `apt-get autoremove --purge -y` (replaces `deborphan`, which was removed from Debian 13 `trixie`) | 5172 -> 4999 MB | **173 MB** | **Low:** Removes unreferenced build/library dependencies (`libclang-cpp19`, `libdrm-nouveau2`, `libdrm-radeon1`, `libllvmspirvlib19.1`, `libasan8`, `libtsan2`, etc.). |
| `localepurge` (`tr` + `en` kept) | Installed Debian `localepurge` (`0.7.3.11`) configured for `en`, `en_US`, `en_US.UTF-8`, `tr`, `tr_TR`, `tr_TR.UTF-8`, `MANDELETE` | 4999 -> 4650 MB | **349 MB** | **Low:** Non-`tr`/`en` UI translations and localized manpages removed; `tr_TR.UTF-8` and `en_US.UTF-8` preserved. |
| `dpkg` `path-exclude` (`/etc/dpkg/dpkg.cfg.d/01-lodos-slim`) | Standard Debian slim excludes for `/usr/share/{doc,man,groff,info,lintian,linda,help,locale}` keeping `doc/*/copyright`, `en*`, `tr*`, `C*`, `locale.alias`, plus `i18n/locales` pruning (`en_US`, `tr_TR`, `C`, `i18n*`, `iso14651_t1*`, `translit_*`) | 4650 -> 4580 MB | **70 MB** | **Low:** Future `apt-get install` stays slim; `copyright` license files retained for GPL compliance. |
| Duplicate GPU drivers (guarded) | Guarded `apt-get -s purge` for unused VA/VDPAU/DRM packages + removed unused `dri/{crocus,d3d12,i915,iris,nouveau,r300,r600,radeonsi,virtio_gpu,vmwgfx}_dri.so` symlinks and unused `vulkan/icd.d` JSONs | 4580 -> 4580 MB | **0 MB** on PC (`<1 MB` symlinks) | **Low (guarded):** Guard prevented cascading purge of `libdrm-intel1`/`libdrm-amdgpu1`/`libvdpau1` which `mesa-libgallium`/`phoc`/`weston` still depend on in Debian `trixie`. On phone with `/opt/mesa-lodos`, replacing `mesa-libgallium` + `libllvm19` + `libz3-4` saves **~195 MB**. |
| Apt caches & lists | `apt-get clean` + cleared `/var/lib/apt/lists/*` and `/var/cache/apt/*` | 4580 -> 4396 MB | **184 MB** | **Low:** Requires `apt-get update` before next `apt-get install`. |
| User/Flatpak/log/tmp leftovers | Cleared `/root/.local/share/flatpak`, `/root/.cache/*`, `/home/*/.cache/*`, `/tmp/*`, `/var/tmp/*`, `/var/log/*.log`, `/var/log/apt/*` | 4396 -> 2014 MB | **2382 MB** | **Low–Medium:** Removes `T406` Flatpak runtime (`~2.3 GB`) and browser/app caches (rebuilt on first app launch). |
| **Total (`scripts/rootfs-slim.sh` on `build/pc-rootfs`)** | Full run logged in `orch/logs/T450-slim.out` | **6755 -> 2010 MB** | **4745 MB (70.2%)** | **Verified:** `SMOKE_OK=1` (`nautilus`, `gnome-text-editor`, `phosh`, `python3`, `apt-get check`). |
| **Archive compression (`zstd -19 --long`)** | `tar --sort=name ... \| zstd -19 --long -T0` on the `2010 MB` tree | 2010 MB tree -> **507 MB** `.tar.zst` | **~75% wire reduction** | **Low:** Supported natively by `native/lodos-rootfs` (`zstd 0.13`); `--long` uses a 128 MB window during compression/decompression. |

### Optional App-Tier Cuts (Not Applied Automatically by `scripts/rootfs-slim.sh`)

| Option | Measured After | Extra Saved | Risk |
| --- | --- | --- | --- |
| Purge `libreoffice-*`, `weston`, `papers`, `loupe`, `file-roller` | `1594 MB` | **420 MB** | Removes office writer & secondary viewers not in phone `DESKTOP_APPS_PACKAGES` |
| Also purge `epiphany-browser` (keep `firefox-esr`) | `1464 MB` | **130 MB** | Single browser (`firefox-esr`); removes WebKitGTK stack |

---

## Smoke Verification (`orch/logs/T450-slim.out`)

Executed via `bash scripts/rootfs-slim.sh build/pc-rootfs | tee orch/logs/T450-slim.out` (working on an isolated copy under `build/.rootfs-slim.*` via `PC_BACKEND=proot` / `scripts/pc-guest.sh`):

- `SIZE_BEFORE_MB=6755`
- `SIZE_AFTER_MB=2010`
- `ARCHIVE_MB=507`
- `SMOKE_OK=1` (`phoc` headless `nautilus --version` -> `GNOME nautilus 48.3`, `gnome-text-editor --version` -> `Text Editor 48.3`, `phosh --version` -> `Phosh 0.46.0`, `python3 -c 1`, `apt-get check`)
