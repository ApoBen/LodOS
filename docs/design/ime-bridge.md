# IME bridge protocol

The Android app and guest `lodos-ime` client exchange UTF-8, newline-delimited commands over the AF_UNIX socket `<filesDir>/run/ime.sock` (D15). Each command is a single line; command and enum names are ASCII. Text payloads use unpadded-free standard Base64 (`NO_WRAP`) of UTF-8 bytes. A protocol version handshake is `hello 1` in either direction.

App to guest:

* `commit <base64(utf8)>` commits text.
* `preedit <base64(utf8)> <cursor>` sets composing text; cursor is a nonnegative Unicode code point offset in the decoded text.
* `delete <before> <after>` deletes counts of Unicode code points surrounding the cursor; both are nonnegative.
* `key <name>` sends one of `Enter`, `BackSpace`, `Tab`, `Left`, `Right`, `Escape`.
* `hello 1` starts protocol negotiation.

Guest to app:

* `show <purpose>` requests the Android IME with purpose `normal`, `digits`, `email`, `url`, or `password`.
* `hide` dismisses the Android IME.
* `surrounding <base64(utf8)> <cursor> <anchor>` reports surrounding text and nonnegative Unicode code point offsets.
* `hello 1` starts protocol negotiation.

Receivers reject unknown commands, wrong field counts, invalid UTF-8/Base64, negative counts, unsupported purposes, and unsupported key names. Lines do not include their newline terminator when passed to the decoder.

## Transport (app side)

* `ImeSocketServer` (`input/`) listens on `<filesDir>/run/ime.sock` (filesystem AF_UNIX via `LocalSocket.bind` + `LocalServerSocket(fd)`); started in `DisplayActivity.surfaceCreated`, closed in `surfaceDestroyed`/`onDestroy`. One client; a newer connection replaces the old one.
* `ImeSession` (pure Kotlin) owns one connection: encodes app->guest lines, answers guest `hello 1` once, forwards `show`/`hide`, keeps the last `surrounding` text, and counts rejected lines in `rejected`.
* `deleteSurroundingText` UTF-16 counts are converted to code points via the last `surrounding` text (`ImeSession.deleteUtf16`); without surrounding text the counts pass through.

## Keys (guest side)

`key <name>` is delivered as a press and release on a `zwp_virtual_keyboard_v1` created for the seat (`native/lodos-ime/src/im.rs`). Codes are Linux evdev values (`src/keys.rs`): `Escape` 1, `BackSpace` 14, `Tab` 15, `Enter` 28, `Left` 105, `Right` 106. The keyboard receives a minimal xkb keymap (`keys::keymap_text`, `XKB_V1`) through a memfd, sized with its trailing NUL; each key maps to xkb keycode `evdev + 8` under names `<ESC>`, `<BKSP>`, `<TAB>`, `<RTRN>`, `<LEFT>`, `<RGHT>`. Event time is milliseconds since the bridge started. If the compositor lacks `zwp_virtual_keyboard_manager_v1`, key messages are logged and dropped.

## Keyboard mode

Setting: `LodosSettings.keyboard` (SharedPreferences `lodos_settings`, key `keyboard`), chosen in SettingsActivity ("Keyboard"). Values are `KeyboardMode.pref`:

* `android` (`ANDROID_IME`, default; unknown/missing values fall back to it): the app runs the IME bridge. `ImeSocketServer` starts in `DisplayActivity.surfaceCreated`, `showSoftInput` is called on guest `show`.
* `squeekboard` (`GUEST_OSK`): the app does not start `ImeSocketServer`, never calls `showSoftInput`, and `onCreateInputConnection` returns null. The guest squeekboard provides the on-screen keyboard.

Env passed to the guest (`KeyboardMode.guestEnv`, merged by `SettingsEnv.toEnv`, forwarded by `GuestSessionService`):

* `LODOS_OSK=squeekboard` (GUEST_OSK) or `LODOS_OSK=none` (ANDROID_IME). Guest must honour this: `squeekboard` => start squeekboard and phosh OSK; `none` => do not.
* `LODOS_IME=0` (GUEST_OSK) or `LODOS_IME=1` (ANDROID_IME). `1` => guest `lodos-ime` bridge connects to the app socket; `0` => it does not.
  Guest side: `scripts/lib/keyboard-env.sh` (`lodos_osk_on`, `lodos_ime_on`, `lodos_xkb_layout`), used by `scripts/pc-guest-init.sh`.

## Build

`scripts/build-lodos-ime.sh <x86_64|aarch64>` builds static musl `lodos-ime` (`--features wl`, pure-Rust wayland-client backend; no `client_system`/`dlopen`) into `build/lodos-ime/<arch>/lodos-ime`. `--version` prints `lodos-ime <ver>` and exits 0 without connecting.

## Hardware keyboard layout

Setting: `LodosSettings.keyboardLayout` (SharedPreferences `lodos_settings`, key `keyboard_layout`), chosen in SettingsActivity ("Hardware keyboard layout"). Values are `KeyboardLayout.pref` (xkb layout codes: us, gb, tr, de, fr, es, it, ru) or `auto` (default).

* `auto`: layout derived from the device language (`Locale.getDefault().language`, e.g. `tr` -> tr); unknown languages -> us.
* Explicit value: used as-is; unknown stored values fall back to the locale default.

Env passed to the guest (`KeyboardLayout.guestEnv`, merged by `SettingsEnv.toEnv`, forwarded by `GuestSessionService`): `XKB_DEFAULT_LAYOUT=<code>`. The guest compositor applies it as the xkb default layout for physical BT/USB keyboards (guest side: T156). Turkish is the Q layout (`tr`, no variant).

## APK staging

* Lib: `android/app/src/main/jniLibs/arm64-v8a/liblodos_ime.so` = static musl aarch64 `lodos-ime` (`build/lodos-ime/aarch64/lodos-ime`), staged by Gradle `stageImeClient` (preBuild) and `scripts/stage-jnilibs.sh`. Kept uncompressed/with symbols like `liblodos_audio_relay.so`, so Android extracts it executable into `nativeLibraryDir`.
* Guest binary: `/usr/local/bin/lodos-ime`, bound from `<nativeLibraryDir>/liblodos_ime.so` (`session/ImeBinds.kt` `imeBinds`) only when `LODOS_IME=1`.
* Socket: app `<filesDir>/run/ime.sock` is the guest `/run/lodos/ime.sock` (runDir is bound to `/run/lodos`). `imeGuestEnv` sets `LODOS_IME_SOCK=/run/lodos/ime.sock` only when `LODOS_IME=1`.
* Wired in `GuestSessionService.buildPlan` via `DesktopLaunchPlan.create(extraBinds, extraEnvOverride)`.
