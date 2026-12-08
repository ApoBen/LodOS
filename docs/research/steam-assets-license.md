# Steam API and Galaxy Communication Assets License Audit

## Scope
- Audit license and provenance of:
  - `steam_api.dll` / `steam_api64.dll` (Valve Steam API)
  - `GalaxyCommunication.exe` (GOG Galaxy client)
  - `experimental-drm-20261029.tzst` (gbe_fork steamclient emulator, downloaded at runtime)

## Assets

### 1. steam_api.dll
**Source:** Valve Corporation (proprietary Steam API)
**Location:** `android/winlator/src/main/assets/steampipe/steam_api.dll`
**SHA-256:** `4cc9dfcab8b4df0db507fa91d0acec6e58693fd4edd78dc80d39bda8072d08ed`
**License:** Proprietary (Valve), not GPL-3 compatible
**Redistributable:** No (must be replaced with gbe_fork in APK for pre-release)
VERDICT steam_api.dll gpl3_compat=no redistribute=no action=remove-before-release

### 2. steam_api64.dll
**Source:** Valve Corporation (proprietary Steam API)
**Location:** `android/winlator/src/main/assets/steampipe/steam_api.dll`
**SHA-256:** `4cc9dfcab8b4df0db507fa91d0acec6e58693fd4edd78dc80d39bda8072d08ed`
**License:** Proprietary (Valve), not GPL-3 compatible
**Redistributable:** No (must be replaced with gbe_fork in APK for pre-release)
**Action:** `remove-before-release` (keep in assets for testing only)

### 2. steam_api64.dll
**Source:** Valve Corporation (proprietary Steam API)
**Location:** `android/winlator/src/main/assets/steampipe/steam_api64.dll`
**SHA-256:** `513430ac8b869b0eed258d9e5feba5176a35446b3b61a63d01ab1d87683cdd1b`
**License:** Proprietary (Valve), not GPL-3 compatible
**Redistributable:** No (must be replaced with gbe_fork in APK for pre-release)
VERDICT steam_api64.dll gpl3_compat=no redistribute=no action=remove-before-release

### 3. GalaxyCommunication.exe
**Source:** GOG.com / GroovePlanet (proprietary Galaxy client)
**Location:** `android/winlator/src/main/assets/gog/GalaxyCommunication.exe`
**SHA-256:** `bf80ad644973ee6c2f950711075f2c0f2ad868d55f0183015f12f16806e4d463`
**License:** Proprietary (GOG Galaxy), not GPL-3 compatible
**Redistributable:** No (must be replaced with GPL-3 compatible alternative for release)
VERDICT GalaxyCommunication.exe gpl3_compat=no redistribute=no action=remove-before-release

### 4. experimental-drm-20261029.tzst (gbe_fork steamclient)
**Source:** `gbe_fork` — fork of Goldberg Steam emulator (`https://gitlab.com/Mr_Goldberg/goldberg_emulator`, fork: `https://github.com/Detanup01/gbe_fork`)
**Download URL:** `https://downloads.gamenative.app/experimental-drm-20261029.tzst`
**Location:** Downloaded at runtime by `SteamService.fetchFileWithFallback()` to `ImageFs.getFilesDir()` (`android/winlator/.../SteamService.kt:2443`)
**Archive SHA-256:** `01c1d8dbc1fcd827c565ea87c2cf786e3e95f359456e68b2a5579db2c1f17648` (15527222 bytes; etag `ed751aaf8ee8ad6531fed736a7514b85-2`)
**Contents (PE32/PE32+ Windows binaries, no LICENSE file in archive):** `steamclient.dll` (`64ce34be…`), `steamclient64.dll` (`319051c7…`), `steamclient_loader_x32.exe` (`093c6968…`), `steamclient_loader_x64.exe` (`0c89b372…`), `GameOverlayRenderer.dll` (`1d5774dc…`), `GameOverlayRenderer64.dll` (`2348ed93…`), `extra_dlls/StubDRM64.dll` (`b3c69278…`)
**License:** **LGPL-3.0** — verified upstream: `gbe_fork` LICENSE = `GNU LESSER GENERAL PUBLIC LICENSE v3`; the archive's PE strings contain the build path `D:\a\gbe_fork\gbe_fork\build\deps\win\vs2022\...` (GitHub Actions CI build of this fork), confirming provenance. Bundled deps are permissive (OpenSSL Apache-2.0, protobuf BSD, zlib, curl, mbedtls, imgui, etc. per upstream `CREDITS.md`).
**GPL-3 compatibility:** Yes — LGPL-3.0 §3 permits combining with GPL-3 code; redistributable in binary form provided the user can relink/replace the library and the license text is shipped (LGPL-3.0 §4/d-e).
**Verification Status:** VERIFIED (2026-12-09) via upstream LICENSE + PE build-path strings; no LICENSE file inside the archive itself — must ship `LGPL-3.0` text alongside when bundling.
**Redistributable:** Yes (LGPL-3.0 binary redistribution allowed; ship license text + offer source per §4). Not bundled in repo — downloaded at runtime; keep runtime download, add LGPL-3.0 notice.
VERDICT experimental-drm gpl3_compat=yes redistribute=yes action=bundle

## Implementation Notes

- **Steam API DLLs:** These are replaced with gbe_fork DLLs in `SteamUtils.replaceSteamApi()` (GameNative SteamUtils.kt:281). For T469 release, keep in assets for testing but must be removed before release.
- **GalaxyCommunication.exe:** Used by GOG games. Must be replaced with GPL-3 compatible alternative (e.g., gog galaxy standalone or alternative backend) before release.
- gbe_fork (experimental-drm): VERIFIED LGPL-3.0 (`https://github.com/Detanup01/gbe_fork`, fork of `https://gitlab.com/Mr_Goldberg/goldberg_emulator`). GPL-3-compatible. Keep the runtime download; ship LGPL-3.0 license text + source offer alongside the binaries. Archive PE strings confirm `D:\a\gbe_fork\gbe_fork\build\deps\win\vs2022` build path.

## Upstream References

- GameNative (Steam emulator integration): `https://github.com/utkarshdalal/GameNative` (GPL-3.0-or-later, reference implementation)
- SteamPipeServer (winlator steampipe server): vendored from GameNative, no separate license file
- Steam API DLLs: Valve's proprietary binaries (no source available)
- GalaxyCommunication.exe: GOG's proprietary Galaxy client (no source available)
- gbe_fork: `https://github.com/Detanup01/gbe_fork` (LGPL-3.0; fork of Goldberg emulator `https://gitlab.com/Mr_Goldberg/goldberg_emulator`). Verified via upstream LICENSE + archive PE build-path strings.

## Pre-Release Checklist Items

- [ ] Remove `steam_api.dll` and `steam_api64.dll` from APK before release (replace with gbe_fork)
- [ ] Replace `GalaxyCommunication.exe` with GPL-3 compatible alternative (e.g., gog galaxy standalone or alternative backend)
- [x] Verify gbe_fork license — VERIFIED LGPL-3.0 (GPL-3 compatible); documented in THIRD_PARTY.md
- [x] Add gbe_fork to THIRD_PARTY.md with source URL and verification status
- [ ] Ship LGPL-3.0 license text + source offer alongside experimental-drm binaries at release
- [ ] Test gbe_fork download and integration after replacing Valve's DLLs
- [ ] Ensure SteamPipeServer integration works with gbe_fork instead of valve steam_api.dll
