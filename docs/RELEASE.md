# Alpha Release Checklist

This document defines the repeatable release procedure for LodOS alpha builds (`0.1.0-alpha.N`). Every step must be verified locally and recorded before publishing a GitHub Release tag or APK.

---

## 1. Version Naming & Changelog Prep

- Pick a sequential semantic pre-release tag: `0.1.0-alpha.N` (git tag `v0.1.0-alpha.N`).
- Update `versionCode` (monotonically increasing integer) and `versionName` (`"0.1.0-alpha.N"`) in `android/app/build.gradle.kts`.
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
2. **Legal gate for PanVK-kbase**:
   - Ensure `docs/research/kbase-license.md` (`ask-author` verdict on `kbase_kmod.c` header mismatch) is explicitly cleared before enabling `-Plodos.panvkDir=...` in any public APK.
   - Until cleared, ship public APKs without bundled PanVK and provide separately packaged optional driver tarballs via `scripts/package-gpu-driver.sh` and `scripts/make-driver-index.py`.
3. **Optional Turnip driver (`build/turnip/libvulkan_freedreno.so`)**:
   - Build via `scripts/build-turnip-android.sh` (or `scripts/build-turnip-glibc.sh` for guest usage per `BUILDING.md`).

---

## 4. APK Build & Signing Key Handling

Follow the full build instructions in `docs/BUILDING.md` (specifically sections **Prerequisites**, **Quick start**, **Android app**, and **GPU drivers (Turnip, PanVK-kbase)**):

1. Stage native Android components (`scripts/build-proot.sh`, `scripts/build-rs.sh`, `scripts/build-shm-fill.sh`, `scripts/stage-jnilibs.sh`).
2. **Signing key security rules (NEVER commit keys)**:
   - Store the release keystore (`.jks` / `.keystore`), keystore password, key alias, and `keystore.properties` **strictly outside the git repository** (or in encrypted GitHub Actions secrets for CI releases).
   - Verify `.gitignore` and `git status` before every commit so no `.jks`, `.keystore`, `.p12`, or `.pem` file can ever enter git history.
3. Build and sign the release APK (`cd android && ./gradlew assembleRelease`), then verify:
   - Signature validity (`apksigner verify --verbose app-release.apk`).
   - 16 KB page alignment (`zipalign -c -P 16 4 app-release.apk` and ELF `LOAD` segment alignment `0x4000` on every `.so` inside `lib/arm64-v8a/`).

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
2. Verify tag builds cleanly, push tag, and draft the GitHub Release on `https://github.com/ApoBen/LodOS/releases`:
   - Attach signed APK (`LodOS-0.1.0-alpha.N-arm64.apk`), rootfs tarballs, optional GPU driver tarballs, and `SHA256SUMS.txt`.
   - Paste release notes from `CHANGELOG.md`, known hardware limits from `docs/DEVICES.md`, and onboarding notes (phantom process killer + HyperOS battery permissions).
   - Mark as **Pre-release** while in alpha.

---

## 8. Rollback Procedure

If a regression, broken download manifest, crash on startup, or licensing/packaging defect is found after publishing:

1. Immediately mark the GitHub Release as superseded or remove the broken asset from the release page (and delete the `v0.1.0-alpha.N` release notes pointing users to it) so downloaders (and Obtainium) do not pull a broken APK.
2. **Never rewrite published git history or force-move a public tag** once users have fetched it.
3. If `rootfs-manifest.json` points to a corrupt tarball, restore the previous verified tarball URL/SHA-256 on a forward commit or hotfix `alpha.(N+1)` tag, verify via `scripts/selftest.sh` + hardware smoke tests, and publish `v0.1.0-alpha.(N+1)` with an explanation in `CHANGELOG.md`.
