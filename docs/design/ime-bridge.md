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
