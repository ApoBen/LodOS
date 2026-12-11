// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
//! Key codes and a minimal xkb keymap for the zwp_virtual_keyboard_v1 bridge
//! (docs/design/ime-bridge.md, "Keys").
//!
//! Codes are Linux evdev codes as expected by `zwp_virtual_keyboard_v1.key`.
//! The keymap maps each evdev code to X11-style keycode `evdev + 8`.

use crate::proto::KeyName;

/// Linux input event code (`KEY_*` in linux/input-event-codes.h).
pub fn evdev_code(k: KeyName) -> u32 {
    match k {
        KeyName::Escape => 1,
        KeyName::BackSpace => 14,
        KeyName::Tab => 15,
        KeyName::Enter => 28,
        KeyName::Left => 105,
        KeyName::Right => 106,
    }
}

/// xkb key name used in the keymap (`<NAME>`).
fn xkb_name(k: KeyName) -> &'static str {
    match k {
        KeyName::Escape => "ESC",
        KeyName::BackSpace => "BKSP",
        KeyName::Tab => "TAB",
        KeyName::Enter => "RTRN",
        KeyName::Left => "LEFT",
        KeyName::Right => "RGHT",
    }
}

const ALL_KEYS: [KeyName; 6] = [
    KeyName::Enter,
    KeyName::BackSpace,
    KeyName::Tab,
    KeyName::Left,
    KeyName::Right,
    KeyName::Escape,
];

/// Keysym name for each key in the `symbols` section.
fn keysym(k: KeyName) -> &'static str {
    match k {
        KeyName::Escape => "Escape",
        KeyName::BackSpace => "BackSpace",
        KeyName::Tab => "Tab",
        KeyName::Enter => "Return",
        KeyName::Left => "Left",
        KeyName::Right => "Right",
    }
}

/// Minimal xkb keymap (text form, no trailing NUL) containing only the keys
/// above. Upload with `XKB_V1` format, appending a NUL byte.
pub fn keymap_text() -> String {
    let mut s = String::new();
    s.push_str("xkb_keymap {\n");
    s.push_str("  xkb_keycodes \"lodos\" {\n");
    s.push_str("    minimum = 8;\n    maximum = 255;\n");
    for k in ALL_KEYS {
        s.push_str(&format!("    <{}> = {};\n", xkb_name(k), evdev_code(k) + 8));
    }
    s.push_str("  };\n");
    s.push_str("  xkb_types \"lodos\" {\n");
    s.push_str(
        "    type \"ONE_LEVEL\" {\n      modifiers = none;\n      map[none] = Level1;\n    };\n",
    );
    s.push_str("  };\n");
    s.push_str("  xkb_compatibility \"lodos\" {\n  };\n");
    s.push_str("  xkb_symbols \"lodos\" {\n");
    for k in ALL_KEYS {
        s.push_str(&format!(
            "    key <{}> {{ [ {} ] }};\n",
            xkb_name(k),
            keysym(k)
        ));
    }
    s.push_str("  };\n");
    s.push_str("};\n");
    s
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn keys_evdev_codes() {
        assert_eq!(evdev_code(KeyName::Enter), 28);
        assert_eq!(evdev_code(KeyName::BackSpace), 14);
        assert_eq!(evdev_code(KeyName::Tab), 15);
        assert_eq!(evdev_code(KeyName::Left), 105);
        assert_eq!(evdev_code(KeyName::Right), 106);
        assert_eq!(evdev_code(KeyName::Escape), 1);
    }

    #[test]
    fn keys_keymap_has_names_and_keycodes() {
        let map = keymap_text();
        for k in ALL_KEYS {
            let name = format!("<{}>", xkb_name(k));
            assert!(map.contains(&name), "missing {name}");
            let code = format!("{name} = {};", evdev_code(k) + 8);
            assert!(map.contains(&code), "missing {code}");
            assert!(map.contains(keysym(k)), "missing keysym {}", keysym(k));
        }
    }

    #[test]
    fn keys_keymap_is_nul_free_text() {
        let map = keymap_text();
        assert!(!map.contains('\0'));
        assert!(map.starts_with("xkb_keymap {"));
        assert!(map.ends_with("};\n"));
    }

    #[test]
    fn keys_keymap_has_balanced_braces() {
        let map = keymap_text();
        let open = map.matches('{').count();
        let close = map.matches('}').count();
        assert_eq!(open, close, "unbalanced braces in keymap");
        // nested sections: keymap > keycodes/types/compatibility/symbols
        assert!(open >= 6);
    }

    #[test]
    fn keys_keymap_sections_present_exactly_once() {
        let map = keymap_text();
        for section in [
            "xkb_keycodes",
            "xkb_types",
            "xkb_compatibility",
            "xkb_symbols",
        ] {
            assert_eq!(
                map.matches(section).count(),
                1,
                "section {section} not exactly once"
            );
        }
        // every key entry appears once in keycodes and once in symbols
        for k in ALL_KEYS {
            let name = format!("<{}>", xkb_name(k));
            assert_eq!(map.matches(&name).count(), 2, "{name} should appear twice");
        }
    }

    #[test]
    fn keys_xkb_keycodes_are_evdev_plus_8() {
        let map = keymap_text();
        assert!(map.contains("<ESC> = 9;"));
        assert!(map.contains("<RTRN> = 36;"));
        assert!(map.contains("<BKSP> = 22;"));
        assert!(map.contains("<TAB> = 23;"));
        assert!(map.contains("<LEFT> = 113;"));
        assert!(map.contains("<RGHT> = 114;"));
        for k in ALL_KEYS {
            let line = format!("<{}> = {};", xkb_name(k), evdev_code(k) + 8);
            assert!(map.contains(&line), "missing keycodes line {line}");
        }
    }

    #[test]
    fn keys_symbols_section_has_all_keys() {
        let map = keymap_text();
        assert!(map.contains("minimum = 8;"));
        assert!(map.contains("maximum = 255;"));
        let syms: Vec<&str> = map
            .lines()
            .filter(|l| l.contains("key <"))
            .map(str::trim)
            .collect();
        assert_eq!(syms.len(), 6, "expected 6 symbol lines, got {syms:?}");
        for (k, expected) in [
            (KeyName::Escape, "key <ESC> { [ Escape ] };"),
            (KeyName::BackSpace, "key <BKSP> { [ BackSpace ] };"),
            (KeyName::Tab, "key <TAB> { [ Tab ] };"),
            (KeyName::Enter, "key <RTRN> { [ Return ] };"),
            (KeyName::Left, "key <LEFT> { [ Left ] };"),
            (KeyName::Right, "key <RGHT> { [ Right ] };"),
        ] {
            assert!(
                syms.contains(&expected),
                "missing symbols line {expected} for {k:?}"
            );
        }
    }
}
