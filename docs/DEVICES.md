# Supported Devices & Requirements

This matrix reflects **verified evidence in this repository only**. Models not listed as tested have not been verified on hardware by the project yet.

> **Project status:** LodOS is pre-alpha. No end-user release APK is published yet; all phone and tablet results below come from developer builds and test scripts in `scripts/`.

---

## Status Legend

- **works** — Verified end-to-end for its stated scope (currently development host only).
- **partial** — Boot, GPU compute or Vulkan, and desktop bring-up verified on hardware, but key user-facing pieces (zero-copy display wire-up, DXVK or vkd3d-proton gaming, or full APK session polish) are still in progress.
- **untested** — Driver path exists in upstream Mesa or LodOS configuration, but no hardware run is recorded in this repository.
- **unsupported** — No open-source Android kernel-node Vulkan driver is integrated in LodOS (`DeviceClass.kt` maps the GPU to `Gpu.OTHER` / `none`).

---

## Tested Hardware

| Device | SoC | GPU | Android version | Driver path | Status | Evidence |
| --- | --- | --- | --- | --- | --- | --- |
| **POCO X7 Pro** (`2412DPC0AG`, `rodin`) | MediaTek Dimensity 8400 (`MT6899`, 8x Cortex-A725) | Mali-G720 MC7 (5th-gen Valhall CSF, arch 12) | Android 15 / 16 (HyperOS, unrooted, 4 KB pages) | PanVK-kbase (`/dev/mali0`, `scripts/build-panvk-jim-glibc.sh`) + Zink; fallback `vk-bridge` | **partial** — `/dev/mali0` opens rootless, PanVK Vulkan 1.4 + Zink `glesprobe` 7/7 pass, the desktop runs; PC games run through Arm's own driver, results in [OYUNLAR.md](OYUNLAR.md) | `docs/research/panvk-kbase.md`, `docs/research/mali-g720-vk.md`, `docs/research/ahb-dmabuf.md`, `docs/research/panvk-dxvk-gap.md`, `docs/screens/T043-phone-phosh.png` |
| **Samsung Galaxy Tab S9 Ultra** (`SM-X910`) | Qualcomm Snapdragon 8 Gen 2 | Adreno 740 | Android 16 (API 36, unrooted) | Turnip (`/dev/kgsl-3d0`, `scripts/build-turnip-glibc.sh`) + Zink | **partial** — Turnip Vulkan 1.4 compute, Zink GLES, Phoc/Phosh GPU render, and AHB GLES import pass, the desktop runs; PC games run, results in [OYUNLAR.md](OYUNLAR.md) | `docs/research/turnip-tablet.md`, `docs/research/zero-copy-display.md`, `docs/screens/T186-tablet-phoc-gpu.png`, `docs/screens/T192-tablet-phosh-gpu.png` |
| **PC Dev Box (Linux x86_64)** | x86_64 desktop host | Intel Arc (dev host only) | Linux host (not Android) | Native host Vulkan + `vk-bridge` + headless `lodos-wl` + `proot` Debian 13 | **works** (dev only) — Phosh, GTK4 apps, Xwayland, `squeekboard` OSK, PulseAudio relay, Zink GL 4.6 all verified | `docs/research/S2-pc-desktop.md`, `docs/research/S5-audio.md`, `docs/research/keyboard.md`, `docs/screens/T038-phosh.png`, `docs/screens/T050-gnome-calculator.png`, `docs/screens/T065-xterm.png` |

---

## GPU Family Support Outlook

`android/app/src/main/java/org/lodos/app/device/DeviceClass.kt` currently classifies GPUs into three buckets: `Gpu.MALI` (`panvk`), `Gpu.ADRENO` (`turnip`), and `Gpu.OTHER` (`none`).

| GPU Family | Kernel node / Driver path | Status | Reason & Repo Evidence |
| --- | --- | --- | --- |
| **Qualcomm Adreno 6xx / 7xx** | `/dev/kgsl-3d0` — Mesa **Turnip** (`libvulkan_freedreno.so`) + Zink | **partial** (A740 tested; others **untested**) | Turnip accesses KGSL without root on Android. Adreno 740 is verified on Galaxy Tab S9 Ultra (`docs/research/turnip-tablet.md`, `docs/research/turnip-android.md`). Other Adreno 6xx and 7xx models are untested; Adreno 60x and 61x are classified as weak GPUs (`LOW` Lite tier) in `android/app/src/main/java/org/lodos/app/lite/LiteMode.kt`. |
| **ARM Mali Valhall & 5th-gen CSF** (arch v10, v12, v13 — e.g. G610, G710, G615, G715, G720, Immortalis) | `/dev/mali0` — **PanVK-kbase** (`libvulkan_panfrost.so`) + Zink; fallback `vk-bridge` | **partial** (G720 tested; others **untested**) | PanVK-kbase speaks to Android's `/dev/mali0` CSF kbase node without root (`docs/research/panvk-kbase.md`). Only Mali-G720 MC7 is tested on hardware; vendor kbase versions and ioctl allowlists vary by kernel. Upstream Mesa PanVK still flags v11 (G615) behind `PAN_I_WANT_A_BROKEN_VULKAN_DRIVER=1`, and PanVK is opt-in during APK builds (`-Plodos.panvkDir=...`) pending licensing confirmation (`docs/research/kbase-license.md`). |
| **ARM Mali Bifrost** (arch v6, v7 — e.g. G52, G57, G72, G76) | `/dev/mali0` — PanVK (experimental) or `vk-bridge` | **untested** | Upstream PanVK gates Bifrost v6 and v7 behind `PAN_I_WANT_A_BROKEN_VULKAN_DRIVER=1` and lacks CSF hardware features (`docs/research/panvk-dxvk-gap.md`). `LiteMode.kt` also puts Mali-G5x and G6x in the `LOW` performance tier (`android/app/src/main/java/org/lodos/app/lite/LiteMode.kt`). No Bifrost device has been tested yet. |
| **PowerVR, Samsung Xclipse (RDNA), & other GPUs** | None (`gpuDriver = "none"`, CPU/pixman fallback) | **unsupported** / **unknown** | `android/app/src/main/java/org/lodos/app/device/DeviceClass.kt` maps all non-Mali, non-Adreno GPUs to `Gpu.OTHER` with no GPU driver. No open-source Android kernel-node Vulkan driver is integrated for PowerVR or Xclipse, and `vk-bridge` has not been verified on them. |

---

## System Requirements

All requirements below come directly from the Android build configuration and runtime checks in this repository:

- **CPU architecture:** **64-bit ARM (`arm64-v8a`) only.** `android/app/build.gradle.kts` filters native ABIs strictly to `arm64-v8a`. 32-bit ARM (`armeabi-v7a`) and Android x86/x86_64 builds are not supported.
- **Android version:** **Android 10 or newer** (`minSdk = 29`, `targetSdk = 36`, `compileSdk = 36` in `android/app/build.gradle.kts`).
  - **Android 12+ (API 31+):** Android's phantom process killer can terminate child Linux processes unless disabled or relaxed; LodOS detects this during onboarding (`android/app/src/main/java/org/lodos/app/onboarding/OnboardingChecks.kt`, `docs/research/P1-setup.md`).
  - **Page size (4 KB vs 16 KB):** Native Android libraries are compiled with 16 KB ELF alignment flags (`-Wl,-z,max-page-size=16384` in `android/app/build.gradle.kts`), and the rebuilt `libtermux.so` uses 16 KB segments. However, both tested Android devices run 4 KB kernels; 16 KB page-size devices have not been verified on hardware yet.
- **Root access:** **Not required.** All tested paths (`proot`, `lodos-wl`, `/dev/mali0`, `/dev/kgsl-3d0`, `lodos-audio`) run unrooted.
- **RAM:** Automatic hardware tiers in `android/app/src/main/java/org/lodos/app/lite/LiteMode.kt` (see `docs/research/lite-mode.md`):
  - **4–6 GB (`LOW` / Lite mode, `<= 6144 MB` RAM or `<= 4` CPU cores or weak GPU):** Animations disabled, 30 fps cap, `0.75` compositor scale, `minimal` rootfs flavor.
  - **8 GB (`MID`, `<= 8192 MB`):** Animations enabled, 60 fps cap, `1.0` scale, `full` rootfs flavor.
  - **12 GB+ (`HIGH`, `> 8192 MB`):** Animations enabled, 120 fps cap, `1.0` scale, `full` rootfs flavor. Recommended for heavier desktop apps and Box64 or Wine experiments.
  - *Note:* Rootless Android cannot configure kernel `zram`, so `zramMb` stays `0` (`docs/research/lite-mode.md`).
- **Storage:**
  - Compressed Debian 13 (`trixie`) arm64 rootfs archives measured in `docs/research/P1-rootfs-release.md`: **~76.5 MB** (lite variant) or **~138.7 MB** (full variant).
  - `android/app/src/main/java/org/lodos/app/setup/RootfsSpace.kt` reserves **4x the compressed archive size** in app storage before extracting (plus 1x in cache for the download).
  - Once Phosh, desktop applications, and optional Box64 or Wine prefixes are installed, plan for **at least 2–4 GB of free internal storage** (more if installing PC games).
- **Form factor:** Phones (`smallestWidthDp < 600`) default to the touch-friendly `mobile` UI (Phosh); tablets (`smallestWidthDp >= 600`) can also select the `gnome` profile (`android/app/src/main/java/org/lodos/app/device/DeviceClass.kt`).

---

## How to Report Your Device

Want to check if LodOS can run on your phone or tablet, or submit a hardware row for this matrix?

1. Enable USB debugging on your Android device (`adb devices`), then run the privacy-filtered collector script on your PC:
   ```bash
   bash scripts/collect-device-info.sh my-device.txt
   ```
   The script dumps `getprop`, `/proc/meminfo`, `/proc/cpuinfo`, `uname -a`, Android SDK/ABI, `/data` free space, and `/dev/mali0` / `/dev/kgsl-3d0` / `/dev/dri` permissions while stripping serial numbers (`ro.serialno`, `ro.boot.serialno`), IMEI, MAC addresses, and `persist.sys.*` user properties.
2. Parse the dump to print a compatibility verdict or Markdown table row via `tools/device-report.py`:
   ```bash
   python3 -I tools/device-report.py my-device.txt
   python3 -I tools/device-report.py my-device.txt --markdown
   ```
3. Verify no personal data appears in the output, then open an issue using the **Device Test Report** template in `CONTRIBUTING.md` (attach redacted logs — never include personal serials or unredacted `/sdcard` paths).
