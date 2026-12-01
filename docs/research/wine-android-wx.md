# Wine PE image mapping under Android W^X / SELinux (T277, T196 blocker)

Scope: research only, no device, no code outside this doc. Checked 2026-12-01.
Sources read: shallow clones in `third_party/src/` (gitignored): Winlator `30aafbd`, GameNative `beb443b`. Hangover 11.16 binaries from `build/hangover/` (T195). Code search on GitHub hit the rate limit, so file-level reads used local clones instead.

## Reuse scan

- https://github.com/brunodev85/Winlator (commit 30aafbd, LGPL-2.1 per GitHub metadata). `app/app/build.gradle`: `targetSdkVersion 28`. No `linker64` anywhere in its Java. Wine/Box64 live in the app's files dir and run directly, which is only legal because targetSdk 28 keeps the old exec rules (see Android rules). Bionic Wine, not glibc. No mprotect/PROT_EXEC PE-mapping patch in the repo; only `sysvshared_memory.c` (memfd for SysV shm).
- https://github.com/utkarshdalal/GameNative (commit beb443b, GPL-3.0). `app/build.gradle.kts`: flavors `legacy`/`legacyXr` = `targetSdk = 28`, `modern`/`modernXr` = `minSdk 29`, `targetSdk = 36`. `useLegacyPackaging = true` for jniLibs. Modern flavor is bionic-only (`BestConfigService.kt`: "glibc is not supported on the modern flavor").
- Modern exec workaround, in `app/src/main/java/com/winlator/core/ProcessHelper.java` (lines ~209, 309, 342), `xenvironment/components/LinuxFexHybrid.java` (lines ~163, 275) and `display/GamescopeScalingCommand.kt` (line ~36): when `BuildConfig.MODERN_ANDROID`, the command is prefixed with `/system/bin/linker64`. Comment in code: "Modern Android refuses to exec from the app's data dir; go through the linker". Wine runs as `linker64 bin/wine`; FEX x64 path as `linker64 <parent> 1 linker64 <fexBin> <x64 wine>`. This avoids execve from data, but the PE file itself is still read from app data.
- GameNative `app/src/main/cpp/proot/` (termux/proot fork, https://github.com/termux/proot): proot is shipped in jniLibs. Same model as LodOS D4.
- GameNative `app/src/main/java/com/winlator/xenvironment/ImageFsInstaller.java` (~line 90): modern flavor needs an extra prebuilt `libredirect-bionic-wx.so` / `-wx-minimal.so` preload. Source not in repo (prebuilt asset), so its purpose is unverified; the name suggests a W^X shim. Not inspected further.
- GameNative wine patches / proton-wine source: not in the clone (prebuilt `.wcp` only, see docs/research/S4-wine-prebuilt.md). Not verified how they map PE images.
- https://github.com/AndreRH/hangover (LGPL-2.1, Wine 11.16 source we run). The error string is in the shipped binary: `build/hangover/root/usr/lib/wine/aarch64-unix/ntdll.so` contains `noexec filesystem?` (the `map_image_into_view` failure path). Our log line matches it.
- https://github.com/FEX-Emu/FEX, https://github.com/ptitSeb/box64: already ruled in (docs/research/S4-wine.md). Not re-checked.
- https://github.com/tur-dists/hangover-libarm64ecfex: Termux deb, rejected (docs/research/S4-wine-prebuilt.md).

targetSdk summary: Winlator 28; GameNative legacy 28 / modern 36; LodOS 35 (`android/app/build.gradle.kts`). Only the 28 builds run files from the data dir without the linker wrapper.

## Android rules

- Android 10 (API 29) behavior change: for apps targeting API 29+, untrusted_app cannot `execve()` files from its home (data) directory. Apps targeting 28 keep the old rule. Source: https://developer.android.com/about/versions/10/behavior-changes-10 ; AOSP sepolicy history: https://gerrit.omnirom.org/plugins/gitiles/android_system_sepolicy/+/0dd738d810532eb41ad8d90520156212ce756648%5E%21 (the "Enforce execve() restrictions for API > 28" change; compat domains untrusted_app_25/27 keep execve from home). `dlopen()` of data-dir files is still allowed.
- `execmod` is the SELinux check for making a writable file-backed mapping executable (`mprotect` to PROT_EXEC after writes, e.g. text relocations). Source: https://people.redhat.com/drepper/selinux-mem.html (EACCES on mprotect of a written private file mapping). On Android: granted to untrusted_app for app-data/ASEC in 2014 for NDK text relocations; a 2016 AOSP change by Daniel Micay (https://gitlab.cs.fau.de/Matombo/AndroidSystemSEPolicy/-/commit/dc083f596d0dc84f1af0b7656dab982a7ffb13e4, mirror of AOSP) narrowed it with neverallow rules. Exact current policy for untrusted_app on API 35 not verified against a current sepolicy.
- Our symptom fits this: Wine maps the PE section MAP_PRIVATE from an app-data file, applies base relocations (writes), then mprotects the section to RX. That is the execmod pattern. Hypothesis, not confirmed: no AVC line was read (T196 a8: logcat/dmesg not visible from shell).
- execmem (anonymous PROT_EXEC) is what Android JIT relies on, so anonymous exec pages are expected to be allowed for app domains. Not verified in this session.
- memfd: Android blocks `execveat()` on memfd for untrusted_app (community report, unverified). `mmap(PROT_EXEC)` of a memfd is untested. Treat memfd as a test candidate, not a fix.
- Play Store: since 2025 new apps and updates must target a recent API (Android 15 / API 35 at that time; likely higher by 2026, check Play Console policy). targetSdk 28 (Winlator/GameNative legacy) therefore cannot ship on Play. Dropping to 28 is not an option for LodOS.
- Not verified: whether `/system/bin/linker64` changes the execmod outcome. It only removes the execve check. The PE file still comes from app data, so expect the same mprotect denial (GameNative modern works, which suggests their Wine images avoid the path, but that is unconfirmed).

## Options for LodOS

1. **Wine patch: anonymous copy fallback in `map_image_into_view`** (recommended). On `mprotect` EACCES for an image section, `mmap` MAP_ANONYMOUS|MAP_PRIVATE, memcpy the section, apply relocations there, mprotect to the required protection. No file-backed exec mapping, so no execmod. targetSdk stays 35. Effort: M (rebuild Hangover ntdll.so from the 11.16 source, ~1-2 days incl. test). Risk: memory cost for large DLLs, possible behavior change for sections that rely on file sharing; needs D33 exception (currently "no own wine build"). Patch goes to `patches/wine-hangover/` with README (LGPL-2.1, upstreamable: maybe, check Wine's own noexec handling first).
2. **Ship PE/ntdll as jniLibs (`lib*.so`) in nativeLibraryDir** (D4 precedent). Effort: S to test, M to ship (renaming + loader paths). Risk: unknown whether untrusted_app `execmod` on `apk_data`/`app_lib` labels is allowed; likely still denied for relocated writes. Test first with one DLL.
3. **memfd copy + PROT_EXEC mmap.** Effort: S test. Risk: untested on Android 15 SELinux; `execveat` on memfd is blocked, mmap-exec may be too. Keep as fallback to option 1.
4. **Launch Wine via `/system/bin/linker64`** (GameNative modern pattern). Effort: S. Risk: low value for our case; addresses execve from data, not the mprotect denial. Do not expect a fix.
5. **targetSdk 28 / legacy build.** Rejected: Play policy, and it would undo D4 targetSdk-OK decision.

Confirm step before option 1 (cheap, no code): on the tablet after `hello.exe` fails, run `adb shell 'logcat -b all -d | grep -i avc'` and look for `execmod` with `scontext=u:r:untrusted_app`. If AVC lines are empty, the check is blocked; then use a 5-line test that mmaps a copy of a relocated DLL with PROT_EXEC in app domain vs anonymous.

VERDICT: patch Hangover wine `map_image_into_view` to copy relocated image sections into anonymous PROT_EXEC memory on mprotect EACCES (keeps targetSdk 35); confirm execmod via AVC or a 5-line mmap test first.

Next task (concrete): T278 tablet-only probe: (a) capture AVC for the T196 hello.exe failure; (b) if execmod, build Hangover 11.16 ntdll with the anonymous-copy patch (source from AndreRH/hangover at the 11.16 tag, under `third_party/src/`), package it into `build/hangover/`, rerun `scripts/tablet-hangover-smoke.sh` with `WINEDEBUG=+err,+loaddll` and expect `LODOS_WIN_OK 8`. Env for the run unchanged: `WINEPREFIX=/root/.wine-lodos HODLL64=libarm64ecfex.dll`.

## Limits

- No device access; no AVC log read; no Wine code read beyond the binary string match.
- GitHub code search was rate-limited; repo facts come from shallow clones at the commits above.
- Android policy statements are from web search results and AOSP history, not a current sepolicy dump.
