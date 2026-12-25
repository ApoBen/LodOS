# Alpha Release Checklist

This document defines the repeatable release procedure for LodOS alpha builds (`0.1.0-alpha.N`). Every step must be verified locally and recorded before publishing a GitHub Release tag or APK.

---

## 0. Before the first release

- [ ] History cleanup (geçmiş temizliği): Abdullah'ın kararı. It rewrites published history (force push), so it is only possible before the first release (see section 8). Not started; ask first. It must also cover: a personal remark about a Steam account in `ai.md` (removed 2026-12-23, still in older commits) and the removed pictures (`T447-gamecenter.png`, old game screenshots).

---

## 1. Version Naming & Changelog Prep

- Pick a sequential semantic pre-release tag: `0.1.0-alpha.N` (git tag `v0.1.0-alpha.N`).
- The app version is not edited by hand: `android/app/build.gradle.kts` reads `versionName` from a `vX.Y.Z[-alpha.N]` tag on `HEAD`, else from the repo-root `VERSION` file (`bash scripts/bump-version.sh 0.1.0-alpha.N`), and derives `versionCode` as `major*1000000 + minor*10000 + patch*100 + alpha.N`.
- Move items from `## [Unreleased]` in `CHANGELOG.md` into `## [0.1.0-alpha.N] - YYYY-MM-DD`, then create a fresh empty `## [Unreleased]` header above it.

---

## 2. Automated Verification Gates (Pure PC)

Run every check below from the repository root (`LC_ALL=C`):

1. **Pure-PC self-test suite** (`fail=0`, `skip=0` on a host with `gcc` + `cargo` + `libxkbcommon-dev`):
   ```bash
   bash scripts/selftest.sh
   ```
   Also run host native Rust workspace checks directly if desired:
   ```bash
   bash scripts/ci-native.sh
   ```
2. **SPDX & third-party license audit** (must output `nospdx=0` and `incompat=0`):
   ```bash
   python3 -I tools/license-audit.py .
   python3 -I tools/test_license_audit.py
   ```
   Confirm every newly added source file carries:
   - `SPDX-License-Identifier: GPL-3.0-or-later`
   - `Copyright (C) 2026 LodOS contributors`
3. **Patch documentation validation**:
   ```bash
   bash scripts/check-patches.sh
   python3 -I scripts/check-patch-docs.py .
   ```
4. **Device report tests & Android JVM unit tests**:
   ```bash
   python3 -I tools/test_device_report.py
   cd android && ./gradlew testDebugUnitTest
   ```
5. **Privacy & secrets scan**:
   - Confirm zero personal device serials, emails, `/home/<user>` paths, or signing credentials appear in `git diff`.
   - Confirm `orch/local/`, `third_party/src/`, `build/`, and keystore files remain untracked.

---

## 3. GPU Driver & Rootfs Release Staging

1. **Rootfs tarball & manifest**:
   - Fetch base rootfs (`scripts/fetch-rootfs.sh`) and build deterministic tarballs (`scripts/make-rootfs-release.sh` for full and `--variant lite`).
   - Verify the uploaded archive SHA-256 and update `android/app/src/main/assets/rootfs-manifest.json` with immutable release URLs and real digests (replacing any placeholder values).
   - Upload both archives to the **same** release as the APK. The app downloads its Linux system from there; without them no install works.
   - `bash scripts/check-release-apk.sh <apk> --rootfs build/release` must print `RELEASE_APK_OK`.
   - `bash scripts/pc-clean-install-test.sh` must print `CLEAN_INSTALL_OK`. Then install the APK on a phone **without** old LodOS data and on a second device; only that counts as done.
2. **Legal gate for PanVK-kbase**:
   - The bundled driver must come from `scripts/build-panvk-kbase-glibc.sh` (licence: `LICENSES/panvk-kbase-NOTICE.md`). The JimVulkan build (`-Plodos.panvkDir=...`) must not be in a public APK until its `ask-author` verdict is cleared (`docs/research/kbase-license.md`).
3. **Optional Turnip driver (`build/turnip/libvulkan_freedreno.so`)**:
   - Build via `scripts/build-turnip-android.sh` (or `scripts/build-turnip-glibc.sh` for guest usage per `BUILDING.md`).

---

## 4. APK Build & Signing Key Handling

Follow the full build instructions in `docs/BUILDING.md` (specifically sections **Prerequisites**, **Quick start**, **Android app**, and **GPU drivers (Turnip, PanVK-kbase)**):

1. Stage native Android components (`scripts/build-proot.sh`, `scripts/build-rs.sh`, `scripts/build-shm-fill.sh`, `scripts/stage-jnilibs.sh`).
2. **Signing key security rules (NEVER commit keys)**:
   - Store the release keystore (`.jks` / `.keystore`), keystore password, key alias, and key password **strictly outside the git repository** or in encrypted GitHub Actions secrets. `.gitignore` excludes `*.jks` and `*.keystore`.
3. Build and sign the release APK (`cd android && ./gradlew assembleRelease`), then verify:
   - Signature validity (`apksigner verify --verbose app-release.apk`).
   - 16 KB page alignment (`zipalign -c -P 16 4 app-release.apk` and ELF `LOAD` segment alignment `0x4000` on every `.so` inside `lib/arm64-v8a/`).

### Release keystore (you generate it)

1. Create the keystore once, outside the repository, and back it up:
   ```bash
   keytool -genkeypair -v -keystore "$HOME/lodos-release.jks" -alias lodos \
     -keyalg RSA -keysize 4096 -validity 10000 -storetype PKCS12
   ```
2. Local release build — set the four values in `android/local.properties` (gitignored) or the environment:
   ```properties
   LODOS_KEYSTORE=/absolute/path/to/lodos-release.jks
   LODOS_KEYSTORE_PASSWORD=...
   LODOS_KEY_ALIAS=lodos
   LODOS_KEY_PASSWORD=...
   ```
   Without all four values the build prints a `T503` warning and signs with the debug key (local testing only, never publishable).
3. CI — add the same values as GitHub repository secrets:
   - `LODOS_KEYSTORE_BASE64` — `base64 -w0 "$HOME/lodos-release.jks"`
   - `LODOS_KEYSTORE_PASSWORD`
   - `LODOS_KEY_ALIAS`
   - `LODOS_KEY_PASSWORD`

   `.github/workflows/release.yml` (manual dispatch or `v*` tag push) decodes the keystore to `$RUNNER_TEMP`, builds `./gradlew assembleRelease`, verifies the signature with `apksigner`, writes `SHA256SUMS`, and uploads the APK plus checksums to a draft GitHub Release for that tag. Passwords reach Gradle only through secret environment variables and are never echoed.

---

## 5. Hardware Smoke Tests (Tablet + Phone)

Run on physical `arm64` hardware (`ANDROID_SERIAL` set in local environment only, never committed) and verify no orphan background processes remain after exit:

1. **Tablet — Qualcomm Adreno 740 / Turnip (`/dev/kgsl-3d0`)**:
   - `bash scripts/tablet-guest-turnip.sh` (Turnip ICD + compute dispatch)
   - `bash scripts/tablet-guest-zink.sh` (Zink GLES over Turnip)
   - `bash scripts/tablet-phoc-gpu.sh` and `bash scripts/tablet-phosh-gpu.sh` (GPU-accelerated Phosh render)
   - `bash scripts/tablet-ahb-selftest.sh` (`AHB_IMPORT_OK`)
2. **Phone — ARM Mali-G720 / PanVK-kbase (`/dev/mali0`) & App E2E**:
   - `bash scripts/phone-guest-panvk.sh` (`MALI0_OPEN_OK`, Vulkan + Zink `glesprobe`)
   - `bash scripts/phone-desktop.sh` and `bash scripts/phone-launcher-desktop-test.sh` (launcher -> `DisplayActivity` -> Phosh unlock & app grid)
   - `bash scripts/phone-audio-test.sh` (guest PulseAudio -> `lodos-audio` AAudio playback)
   - `bash scripts/phone-input-test.sh` (touch & key injection verification)
   - Verify first-run rootfs download/extract, onboarding checks, and `scripts/collect-device-info.sh` output on the release APK.

---

## 6. Screenshots & Website Update

- Verify fresh PNG captures under `docs/screens/` (such as `T043-phone-phosh.png`, `T110-launcher-phosh.png`, `T186-tablet-phoc-gpu.png`, `T192-tablet-phosh-gpu.png`) show non-black, uncorrupted UI frames.
- Update `docs/DEVICES.md` with any newly tested hardware rows and sync `docs/site/` screenshots/copy if needed so the `.github/workflows/pages.yml` deployment reflects the new alpha.

---

## 7. Publish GitHub Release

1. Create an annotated (and ideally GPG-signed) git tag:
   ```bash
   git tag -a v0.1.0-alpha.N -m "LodOS 0.1.0-alpha.N"
   ```
2. Verify tag builds cleanly, push tag, and let `.github/workflows/release.yml` draft the signed APK release (tag push or manual dispatch; it uploads `LodOS-<version>-arm64.apk` and `SHA256SUMS`). Then add the remaining assets and notes:
   - Attach rootfs tarballs and optional GPU driver tarballs.
   - Paste release notes from `CHANGELOG.md`, known hardware limits from `docs/DEVICES.md`, and onboarding notes (phantom process killer + HyperOS battery permissions).
   - Mark as **Pre-release** while in alpha.

---

## 8. Rollback Procedure

If a regression, broken download manifest, crash on startup, or licensing/packaging defect is found after publishing:

1. Immediately mark the GitHub Release as superseded or remove the broken asset from the release page (and delete the `v0.1.0-alpha.N` release notes pointing users to it) so downloaders (and Obtainium) do not pull a broken APK.
2. **Never rewrite published git history or force-move a public tag** once users have fetched it.
3. If `rootfs-manifest.json` points to a corrupt tarball, restore the previous verified tarball URL/SHA-256 on a forward commit or hotfix `alpha.(N+1)` tag, verify via `scripts/selftest.sh` + hardware smoke tests, and publish `v0.1.0-alpha.(N+1)` with an explanation in `CHANGELOG.md`.
