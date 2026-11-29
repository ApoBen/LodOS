# lodos-wl Characterization Test Findings (T241)

No production code behaviour was altered while adding characterization tests across
`native/lodos-wl/src/input_map.rs`, `native/lodos-wl/src/ctl.rs`, and
`native/lodos-wl/src/framebuffer.rs`. Two real mapping bugs were identified in
`native/lodos-wl/src/input_map.rs` and captured with `#[ignore = "bug: ..."]` tests.

## 1. Digit Keycode Offset (`evdev_key`, codes `7..=16`)

In `native/lodos-wl/src/input_map.rs`, Android digit keycodes `7..=16`
(`KEYCODE_0 = 7` through `KEYCODE_9 = 16`) are currently mapped linearly via
`2 + (code - 7)`:

- `KEYCODE_0` (`7`) returns evdev `2` (`KEY_1`) instead of `11` (`KEY_0`).
- `KEYCODE_1..KEYCODE_9` (`8..=16`) return evdev `3..=11` (`KEY_2..KEY_0`) instead of `2..=10` (`KEY_1..KEY_9`).

Every digit key sent from Android is shifted by `+1` on Linux Wayland.

## 2. Swapped / Misrouted Alt and Left-Shift Modifiers (`evdev_key`, codes `57..=60`)

In `native/lodos-wl/src/input_map.rs`:

- Android `KEYCODE_ALT_LEFT` (`57`) and `KEYCODE_ALT_RIGHT` (`58`) return evdev `42` (`KEY_LEFTSHIFT`) instead of `56` (`KEY_LEFTALT`) and `100` (`KEY_RIGHTALT`).
- Android `KEYCODE_SHIFT_LEFT` (`59`) and `KEYCODE_SHIFT_RIGHT` (`60`) both return evdev `54` (`KEY_RIGHTSHIFT`), rather than `42` (`KEY_LEFTSHIFT`) and `54` (`KEY_RIGHTSHIFT`).

## 3. Characterization Notes (Non-Bug Behaviour Preserved)

- **Turkish / OEM keys**: Android OEM keycodes outside the mapped ranges (e.g., `71..=76` corresponding to punctuation / Turkish Q `ğ`/`ü`/`ş`/`ı`/`ö`/`ç` positions on physical keyboards) return `None` from `evdev_key`; compositor relies on UTF-8 / soft-keyboard IME path or unmapped fallback until expanded.
- **`scale_coords`**: rejects `NaN`/`Infinity` and `surface_w <= 0.0 || surface_h <= 0.0`, while allowing negative `x`/`y` or `0.0` output dimensions (preserving linear ratio).
- **`ctl.rs`**: `parse_ctl_line` treats `touch up <slot> <x> <y>` as ignoring `<x> <y>` literally (without parsing them as floats) as long as arity is `3` or `5`. `ping` and `toplevels` require no trailing arguments.
- **`framebuffer.rs`**: `blit` skips slices shorter than `src_w * src_h * 4` silently, clips negative origins cleanly, and uses integer premultiplied alpha blending `(s + (d * inv + 127) / 255).min(255)`.

## T242 Follow-up: Both Mapping Bugs Fixed

The two bugs above were fixed in `src/input_map.rs` and their `#[ignore]` tests
un-ignored:

1. Digits now map `KEYCODE_0` (`7`) -> `KEY_0` (`11`) and `KEYCODE_1..=9`
   (`8..=16`) -> `KEY_1..=KEY_9` (`2..=10`).
2. Modifiers now map `ALT_LEFT` (`57`) -> `KEY_LEFTALT` (`56`), `ALT_RIGHT`
   (`58`) -> `KEY_RIGHTALT` (`100`), `SHIFT_LEFT` (`59`) -> `KEY_LEFTSHIFT`
   (`42`), `SHIFT_RIGHT` (`60`) -> `KEY_RIGHTSHIFT` (`54`).

The characterization tests that asserted the old (buggy) values were updated to
the corrected evdev mappings.
