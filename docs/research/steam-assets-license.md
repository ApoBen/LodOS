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
**VERDICT steam_api.dll** gpl3_compat=no redistribute=no action=remove-before-release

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
**Action:** `remove-before-release` (keep in assets for testing only)

### 3. GalaxyCommunication.exe
**Source:** GOG.com / GroovePlanet (proprietary Galaxy client)
**Location:** `android/winlator/src/main/assets/gog/GalaxyCommunication.exe`
**SHA-256:** `bf80ad644973ee6c2f950711075f2c0f2ad868d55f0183015f12f16806e4d463`
**License:** Proprietary (GOG Galaxy), not GPL-3 compatible
**Redistributable:** No (must be replaced with GPL-3 compatible alternative for release)
**Action:** `remove-before-release` (keep in assets for testing only)

### 4. experimental-drm-20261029.tzst (gbe_fork steamclient)
**Source:** gbe_fork (Goldberg alternative to Valve's Steam client)
**Download URL:** `https://downloads.gamenative.app/experimental-drm-20261029.tzst`
**Location:** Downloaded at runtime by `SteamService.downloadSteamEmulator()` to `ImageFs.getFilesDir()`
**SHA-256:** (from download: 15527222 bytes, `ed751aaf8ee8ad6531fed736a7514b85-2`)
**License:** NOT FOUND (no LICENSE file or documentation in archive; no mention in GameNative THIRD_PARTY_NOTICES)
**Verification Status:** UNVERIFIED - needs explicit license check from upstream
**Redistributable:** Unknown (needs GPL-3 compatibility verification before release)
**Action:** `bundle` (downloaded at runtime) or `remove-before-release` if license is non-GPL-3

## Implementation Notes

- **Steam API DLLs:** These are replaced with gbe_fork DLLs in `SteamUtils.replaceSteamApi()` (GameNative SteamUtils.kt:281). For T469 release, keep in assets for testing but must be removed before release.
- **GalaxyCommunication.exe:** Used by GOG games. Must be replaced with GPL-3 compatible alternative (e.g., gog galaxy standalone or alternative backend) before release.
- **gbe_fork (experimental-drm):** The archive contains `steamclient.dll`, `steamclient64.dll`, `steamclient_loader_x64.exe`, `GameOverlayRenderer*.dll`, and `StubDRM*.dll`. This is a drop-in replacement for Valve's Steam client. Downloaded on first use if not present; caching mechanism ensures re-use.

## Upstream References

- GameNative (Steam emulator integration): `https://github.com/utkarshdalal/GameNative` (GPL-3.0-or-later, reference implementation)
- SteamPipeServer (winlator steampipe server): vendored from GameNative, no separate license file
- Steam API DLLs: Valve's proprietary binaries (no source available)
- GalaxyCommunication.exe: GOG's proprietary Galaxy client (no source available)
- gbe_fork: Not explicitly documented in GameNative repository (likely separate license; needs verification)

## Pre-Release Checklist Items

- [ ] Remove `steam_api.dll` and `steam_api64.dll` from APK before release (replace with gbe_fork)
- [ ] Replace `GalaxyCommunication.exe` with GPL-3 compatible alternative (e.g., gog galaxy standalone or alternative backend)
- [ ] Verify gbe_fork license (GPL-3 or compatible) and document in THIRD_PARTY.md
- [ ] Add gbe_fork to THIRD_PARTY.md if GPL-3 compatible, with source URL and verification status
- [ ] Test gbe_fork download and integration after replacing Valve's DLLs
- [ ] Ensure SteamPipeServer integration works with gbe_fork instead of valve steam_api.dll
