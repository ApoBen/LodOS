# GameNative vendoring

Upstream: https://github.com/GameNative/GameNative.git  
Pinned commit: `f674209e7dc2130f4f1495d51a1d7cb7da7550b1`  
License: GPL-3.0-or-later (compatible with LodOS)

The `com.winlator.*` Java/Kotlin packages, native code, assets, and tests come from this pinned revision. Beyond the `ImageFsInstaller` compatibility edit that skips proprietary redirect-library setup, LodOS adds patch `0001-vsync-pace-vulkan-renderer-updates.patch`. `android/winlator/build.gradle.kts`, its manifest, and CMake integration make the source a library module.

## 0001-vsync-pace-vulkan-renderer-updates.patch

- What changed: `VulkanRenderer` coalesces pending compositor `onUpdateWindowContentDirect` / `onUpdateWindowContent` submissions per window/drawable and flushes them on `Choreographer` VSync ticks via `XServerView.queueEvent` while keeping `FrameRating` updated per guest frame, guards against stale `Drawable.data` fallback when a `GPUImage` has been destroyed, and exposes `setPresentationPaused(boolean)` wired from `XServerView.onPause()` / `onResume()`.
- Why: when a guest game submits frames faster than the display refresh rate (e.g. Hades at >120 FPS on a 60 Hz panel), waking `VulkanRendererContext::renderLoop()` on every frame saturates Android's `SurfaceView` `BLASTBufferQueue` (`Already acquired max frames 5 max:3 + 2` in FIFO mode, or `NO_BUFFER_AVAILABLE` in mailbox mode; observed 3,724–3,785 errors per 60 s run). Pacing compositor presentation to `Choreographer` VSync prevents queue saturation while preserving guest rendering speed.
- How tested: `git apply --check` succeeds on upstream `f674209e7dc2130f4f1495d51a1d7cb7da7550b1`; `./android/gradlew -p android :app:assembleDebug :app:testDebugUnitTest` passes; on-phone `orch/accept/T410.sh` passes (`RES=1280x720 RUN_S=60 GPU=Mali-G720 MC7 FPS_AVG=162.48 FPS_1PCT_LOW=3.98`) and `orch/phone/logcat-check.sh` passes (`LOGCAT_CHECK=ok`, `BLASTBufferQueue` errors reduced from 3,785 to 5).
- Upstreamable: yes; coalescing compositor frame uploads to display VSync fixes `BLASTBufferQueue` saturation for any high-FPS game on Android `SurfaceView` under `VulkanRenderer`.

## STUBS

The direct `app.gamenative.*` imports in unchanged Winlator sources are hosted by small library-local stubs. They provide defaults/no-ops for GameNative app behavior unavailable to the reusable library:

- `stubs/app/gamenative/BuildConfig` and the generated `app.gamenative.R`: library build configuration and resources.
- `MainActivity.java`, `ui/screen/auth/EpicOAuthActivity.java`: app activity placeholders for app-specific UI entry points.
- `PrefManager.kt`: empty account values and host default preferences; no account persistence.
- `SteamBootstrap.kt`, `service/SteamService.kt`: no-op Steam lifecycle/bootstrap and empty app path; Steam login/client services are not part of this module.
- `PluviaApp.kt`, `events/AndroidEvent.kt`: default display size, no HDR capability, and no-op event bus.
- `display/GamescopeSettings.kt`, `display/GameNativeDrm.kt`, `display/GamescopeCommandQueue.kt`, `display/GamescopeServerComponent.java`, `neuralscale/NeuralscaleSettings.kt`: disabled display/DRM integration and no-op optional server/settings.
- `powercontrol/PowerManager.kt`, `powercontrol/ContainerAffinity.kt`, `powercontrol/metrics/FrameTimeRing.kt`: no app power policy or frame metrics.
- `utils/ContainerUtils.kt`, `utils/MarkerUtils.kt`, `utils/PhysXLayout.kt`, `utils/RedistInstallerExtractor.kt`, `enums/Marker.kt`: minimum container marker/PhysX symbols and detectable redistributable IDs needed by Winlator callers/tests.
- `utils/downloader/ContainerFilesDownloaderKt.java`, `utils/downloader/ProgressCallback.java`: report no downloaded file so existing bundled-asset fallbacks are used.
- `utils/FexCodeCaches.kt`, `utils/FexCodeMaps.kt`, `utils/RuntimeCapture.kt`, `utils/LsfgQuickMenuHelper.kt`, `utils/LsfgVkManager.kt`, `shadercache/FossilizeManager.kt`: disable optional app cache, capture, and frame-generation integration.
- `ui/component/dialog/WinComponents.kt`: test-only resource lookup placeholder; titles require the GameNative settings UI.
- `data/GyroSettings.kt`, `data/ShooterModeConfig.kt`, `data/TouchGestureConfig.kt`: the upstream standalone input settings models copied unchanged; they contain no app UI or persistence integration.

## PROPRIETARY GAPS

No proprietary GameNative binaries, archives, keystores, or launcher helpers are included. In particular, the redirect preload layer is absent; games requiring it may not launch correctly. `ImageFsInstaller.installRedirectLibs` remains a LodOS-specific no-op success hook so missing proprietary assets do not block setup. This is an intentional host integration gap, not a replacement implementation.

The module keeps only dependencies required by retained Winlator sources and the upstream versions used for those dependencies. Its native targets build from the open source vendored tree for `arm64-v8a`.

Upstreamable: module integration and app host stubs are LodOS-specific (`no`); `0001-vsync-pace-vulkan-renderer-updates.patch` is `yes` (see section above and `UPSTREAM.md`).

- `0002-login-qr-black-on-white-with-margin.patch` (upstreamable: yes): the Steam login QR code is black on white with a 4-module margin in every theme; it was drawn in theme colours (inverted in the dark theme) without a margin and phones did not recognise it.
- `0003-log-steam-result-of-failed-password-login.patch` (upstreamable: no): logs the name of the result Steam gives for a refused password login, without account data.
- `0004-password-login-without-non-ascii-characters.patch` (upstreamable: yes): the password login removes non-ASCII characters as the token login already did; expected to avoid an InvalidPassword refusal for such passwords (not proven on an account). Also logs yes/no facts about the typed name and password (edge spaces, control or non-ASCII characters, over 64 characters), never the values or their lengths.
- `0005-login-warns-about-passwords-over-64-characters.patch` (upstreamable: yes): the login screen shows a hint under the password field when it is longer than 64 characters.
