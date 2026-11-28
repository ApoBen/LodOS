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
