# Licence audit of the Windows helper binaries

Corrected 2026-12-22. The first version took `steam_api*.dll` for Valve's files and `GalaxyCommunication.exe` for GOG's, from the file names alone. The contents say otherwise.

### 1-2. steam_api.dll, steam_api64.dll
**Location:** `android/winlator/src/main/assets/steampipe/`
**SHA-256:** `4cc9dfcab8b4df0db507fa91d0acec6e58693fd4edd78dc80d39bda8072d08ed`, `513430ac8b869b0eed258d9e5feba5176a35446b3b61a63d01ab1d87683cdd1b`
**Source:** `gbe_fork`. The files contain the build path `D:\a\gbe_fork\gbe_fork\build\deps\win\vs2022\...` and that project's `configs.*.ini` names. They came in with GameNative. The exact gbe_fork version is not known.
**License:** LGPL-3.0, shipped with its text and a source notice (`LICENSES/`).
VERDICT steam_api.dll gpl3_compat=yes redistribute=yes action=ship-with-notice
VERDICT steam_api64.dll gpl3_compat=yes redistribute=yes action=ship-with-notice

### 3. GalaxyCommunication.exe
**Location:** was `android/winlator/src/main/assets/gog/GalaxyCommunication.exe`, removed 2026-12-22
**SHA-256:** `bf80ad644973ee6c2f950711075f2c0f2ad868d55f0183015f12f16806e4d463`
**Source:** not confirmed. A 15360-byte MinGW GCC 15.2 program whose only own string is `GalaxyCommunication`, so a stand-in for GOG's service and not GOG's client. The Comet project (`https://github.com/imLinguin/comet`) publishes such a dummy service; the file was not matched to one of its releases.
**Use:** no LodOS or vendored code opens it.
VERDICT GalaxyCommunication.exe gpl3_compat=unconfirmed redistribute=unconfirmed action=removed

### 4. experimental-drm-20261029.tzst (gbe_fork steamclient)
**Source:** `gbe_fork` — fork of Goldberg Steam emulator (`https://gitlab.com/Mr_Goldberg/goldberg_emulator`, fork: `https://github.com/Detanup01/gbe_fork`)
**Download URL:** `https://downloads.gamenative.app/experimental-drm-20261029.tzst`
**Location:** Downloaded at runtime by `SteamService.fetchFileWithFallback()` to `ImageFs.getFilesDir()` (`android/winlator/.../SteamService.kt:2443`)
**Archive SHA-256:** `01c1d8dbc1fcd827c565ea87c2cf786e3e95f359456e68b2a5579db2c1f17648` (15527222 bytes; etag `ed751aaf8ee8ad6531fed736a7514b85-2`)
**Contents (PE32/PE32+ Windows binaries, no LICENSE file in archive):** `steamclient.dll` (`64ce34be…`), `steamclient64.dll` (`319051c7…`), `steamclient_loader_x32.exe` (`093c6968…`), `steamclient_loader_x64.exe` (`0c89b372…`), `GameOverlayRenderer.dll` (`1d5774dc…`), `GameOverlayRenderer64.dll` (`2348ed93…`), `extra_dlls/StubDRM64.dll` (`b3c69278…`)
**License:** **LGPL-3.0** — verified upstream: `gbe_fork` LICENSE = `GNU LESSER GENERAL PUBLIC LICENSE v3`; the archive's PE strings contain the build path `D:\a\gbe_fork\gbe_fork\build\deps\win\vs2022\...` (GitHub Actions CI build of this fork), confirming provenance. Bundled deps are permissive (OpenSSL Apache-2.0, protobuf BSD, zlib, curl, mbedtls, imgui, etc. per upstream `CREDITS.md`).
**GPL-3 compatibility:** Yes — LGPL-3.0 §3 permits combining with GPL-3 code; redistributable in binary form provided the user can relink/replace the library and the license text is shipped (LGPL-3.0 §4/d-e).
**Verification Status:** VERIFIED (2026-12-09) via upstream LICENSE + PE build-path strings; no LICENSE file inside the archive itself — must ship `LGPL-3.0` text alongside when bundling.
**Redistributable:** Yes (LGPL-3.0 binary redistribution allowed; ship license text + offer source per §4). Downloaded at runtime, not bundled.
VERDICT experimental-drm gpl3_compat=yes redistribute=yes action=runtime-download-with-notice
