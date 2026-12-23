# Turnip in the APK: plan (2026-12-23, implemented the same day)

Two parts on Adreno: Windows games may use Turnip, and the desktop must start after a clean install.
Source: Mesa 26.2.5, MIT, pinned in `scripts/build-turnip-android.sh` and `scripts/build-turnip-glibc.sh`.

## Measured (Tab S9 Ultra, Adreno 740, system driver 0676.77.1, Unigine Heaven DX11 1280x720, ~260 s)
| Driver, DXVK | Lap finished | Night scene | avg fps | worst 1% |
|---|---|---|---|---|
| Qualcomm, 2.6.1 | no, stops at ~190 s (3 of 3 at 720p) | broken | 31-33 (first 185 s) | 5-10 |
| Qualcomm, 2.4.1 | does not start (D3D11CreateDevice fails) | - | - | - |
| Qualcomm, 1.10.3-async | yes (2 of 2) | good | 40.8 / 40.5 | 10.8 / 10.3 |
| Turnip, 2.6.1, `TU_DEBUG=noubwc` | yes (1 of 1) | good | 32.3 | 8.8 |
| Turnip, 2.6.1, flag hint on | yes (1 of 1) | good | 37.9 | 9.5 |

Alien: Isolation (DX11, 1.10.3-async, 720p, same save point): broken tiles with Qualcomm, clean with Turnip in six
camera directions; 58-60 fps at the 60 limit with both.

## The striped picture
Turnip and the Qualcomm driver (used by the app itself) must set `TPL1_DBG_ECO_CNTL1.TP_UBWC_FLAG_HINT` alike on
a740. Mesa leaves it off for a740 and offers a switch: `FD_DEV_FEATURES=enable_tp_ubwc_flag_hint=1`. With it the
picture is clean and compression stays on. Buffers shared with the X server were already linear (modifier 0), so
turning compression off for those only changes nothing (tried). `TU_DEBUG=syncdraw` does not help.
The right value depends on the phone's Qualcomm driver version; only this tablet was tested.

## Part 1: games
1. The bionic library is already in the APK (`lib/arm64-v8a/libvulkan_freedreno.so`). The GameNative wrapper could not
   load it from the APK's library folder; from a folder the app can write to it loads. Copy it to `files/gn/turnip/`
   when missing or after an APK update.
2. Per game setting "Graphics driver": System (default) / Turnip; shown on Adreno only. For Turnip set
   `ADRENOTOOLS_DRIVER_PATH=<files>/gn/turnip/` (with the last slash), `ADRENOTOOLS_DRIVER_NAME=libvulkan_freedreno.so`,
   `ADRENOTOOLS_HOOKS_PATH=<imagefs>/usr/lib`, `FD_DEV_FEATURES=enable_tp_ubwc_flag_hint=1` (a740 only).
3. Per game DXVK version: 2.6.1 / 1.10.3-async (archives already in assets).

## Part 2: desktop on a clean install
Cause: the app points Vulkan at `/usr/share/vulkan/icd.d/lodos_freedreno_glibc.json`, but neither that file nor the
glibc library is in the APK or the rootfs archive, so phoc crashes.
1. Gradle: stage `build/turnip-glibc/libvulkan_freedreno.so` (stripped; about 2 MB compressed with xz) as
   `assets/turnip-lodos/`, next to `mesa-lodos` in `stageWlrAssets`.
2. `GuestSessionService`: `installBundledLibs("turnip-lodos", rootfs/usr/lib/aarch64-linux-gnu/lodos)` on Adreno, and
   write the ICD json from code (that function accepts ELF files only).
3. `GuestGpuEnv.plan`: like the PanVK branch, use Turnip only when library and json exist; otherwise give a reason and
   fall back to software drawing, so a missing file never means a black screen.
4. `scripts/check-release-apk.sh`: `need assets/turnip-lodos/libvulkan_freedreno.so`.
5. Check whether the desktop needs the same flag hint (not tested).

## Acceptance
Clean install on the tablet (separate package id): desktop opens without copying anything by hand; JVM tests for the
missing-file case; Heaven 720p full lap with each driver; Hades once with each driver; phone (Mali) unchanged.
