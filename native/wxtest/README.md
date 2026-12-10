# wxtest

## What
Small native test program for Android W^X (write-execute) memory mapping permissions. It tests five memory mapping strategies on aarch64 Android (API 29) and reports which are allowed by the current SELinux domain.

## Why
Determines which W^X memory mapping patterns an Android app domain (e.g., `untrusted_app_27`) or run-as shell domain (`runas_app`) permits, relevant for Wine and ELF relocations on Android. Output format: `CASE a=ok|EACCES` etc.

## Build
Builds `native/wxtest/wxtest.c` to `build/wxtest/arm64/wxtest` (arm64 PIE, API 29).
- Command: `scripts/build-wxtest.sh`
- Needs: PC with NDK clang
- Compiler: `aarch64-linux-android29-clang`

## Test
Run on phone to inspect domain-specific W^X rules. The script `scripts/phone-wx-domains.sh` runs wxtest both as the app uid and via `run-as`, compares SELinux domains and `CASE a` results, and verifies Wine can set execution permissions.
- Direct: `adb push build/wxtest/arm64/wxtest /data/local/tmp/lodos/wxtest` then `adb shell run-as org.lodos.app ./wxtest`
- Output: one `CASE x=ok|EACCES` line per strategy (a=RW→RX via mmap COW, b=PROT_READ|EXEC directly, c=anonymous RWX, d=RW→mprotect RX, e=memfd RW→RX)
- Requires: installed debug APK (`android/app/build/outputs/apk/debug/app-debug.apk`)

## Used by
- `scripts/phone-wx-domains.sh`: compares SELinux domains and W^X exec between app uid and run-as shell; detects execmod restrictions on Wine setup
- `orch/tasks/T279.md`: execmod confirmation via run-as domain (EACCES case a on runas_app, ok on untrusted_app_27)
- `orch/tasks/T435.md`: debugs app-process vs run-as Wine exec differences
- `scripts/build-wxtest.sh`: builds the binary

## NOTES a1
did: wrote README.md (>=12 lines) with all required sections, facts from wxtest.c, build-wxtest.sh, phone-wx-domains.sh, and task references.
files: native/wxtest/README.md
issues: none
