// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
//! Code point <-> byte offset helpers. The bridge protocol counts Unicode code
//! points; zwp_input_method_v2 counts UTF-8 bytes.

/// Byte offset of code point `cp`. Offsets past the end clamp to `text.len()`.
pub fn cp_to_byte(text: &str, cp: u32) -> usize {
    text.char_indices()
        .nth(cp as usize)
        .map(|(i, _)| i)
        .unwrap_or(text.len())
}

/// Code point index of byte offset `byte`. Offsets past the end clamp to the
/// total length; an offset inside a character counts that character.
pub fn byte_to_cp(text: &str, byte: usize) -> u32 {
    text.char_indices().take_while(|(i, _)| *i < byte).count() as u32
}

/// Convert `before`/`after` code point counts around the cursor (byte offset
/// `cursor`) into byte counts, clamped to the text bounds.
pub fn span_to_bytes(text: &str, cursor: usize, before: u32, after: u32) -> (u32, u32) {
    let cursor = cursor.min(text.len());
    let cur_cp = byte_to_cp(text, cursor);
    let start = cp_to_byte(text, cur_cp.saturating_sub(before));
    let end = cp_to_byte(text, cur_cp.saturating_add(after));
    ((cursor - start) as u32, (end - cursor) as u32)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn cp_byte_conversions() {
        let t = "ğşıİ";
        assert_eq!(cp_to_byte(t, 0), 0);
        assert_eq!(cp_to_byte(t, 1), 2);
        assert_eq!(cp_to_byte(t, 4), t.len());
        assert_eq!(cp_to_byte(t, 99), t.len());
        assert_eq!(byte_to_cp(t, 0), 0);
        assert_eq!(byte_to_cp(t, 4), 2);
        assert_eq!(byte_to_cp(t, t.len()), 4);
        assert_eq!(byte_to_cp(t, 1000), 4);
    }

    #[test]
    fn span_counts_code_points() {
        // cursor after "ğş" (byte 4); delete one code point before and two after
        let t = "ğşıİ";
        assert_eq!(span_to_bytes(t, 4, 1, 2), (2, 4));
        // clamped at both ends
        assert_eq!(span_to_bytes(t, 0, 5, 1), (0, 2));
        assert_eq!(span_to_bytes(t, t.len(), 1, 5), (2, 0));
    }

    #[test]
    fn span_ascii() {
        assert_eq!(span_to_bytes("hello", 3, 2, 1), (2, 1));
    }

    #[test]
    fn byte_to_cp_mid_char_counts_all_earlier_chars() {
        // an offset inside a character counts every char starting before it
        let t = "a😀b"; // 'a' 0..1, '😀' 1..5, 'b' 5..6
        assert_eq!(byte_to_cp(t, 0), 0);
        assert_eq!(byte_to_cp(t, 2), 2); // inside '😀'
        assert_eq!(byte_to_cp(t, 3), 2);
        assert_eq!(byte_to_cp(t, 5), 2);
        assert_eq!(byte_to_cp(t, 6), 3);
    }

    #[test]
    fn cp_to_byte_roundtrip_and_empty() {
        let t = "ğşıİ";
        for cp in 0..=4 {
            assert_eq!(byte_to_cp(t, cp_to_byte(t, cp)), cp);
        }
        // empty text: everything clamps to 0
        assert_eq!(cp_to_byte("", 0), 0);
        assert_eq!(byte_to_cp("", 0), 0);
        assert_eq!(span_to_bytes("", 0, 3, 2), (0, 0));
        // cursor past end clamps to len: start is 1 byte back, nothing after
        assert_eq!(span_to_bytes("ab", 99, 1, 1), (1, 0));
    }

    #[test]
    fn text_four_byte_emoji_span() {
        let t = "a😀b"; // 'a' 0..1, '😀' 1..5, 'b' 5..6
        assert_eq!(cp_to_byte(t, 1), 1); // emoji start
        assert_eq!(cp_to_byte(t, 2), 5); // emoji end
        assert_eq!(byte_to_cp(t, 1), 1);
        assert_eq!(byte_to_cp(t, 5), 2);
        // cursor after the emoji, one cp before: the whole 4-byte emoji
        assert_eq!(span_to_bytes(t, 5, 1, 1), (4, 1));
    }

    #[test]
    fn text_offsets_past_end() {
        let t = "a😀b";
        // past the end clamps to len / total cp count, no panic
        assert_eq!(cp_to_byte(t, 99), t.len());
        assert_eq!(cp_to_byte(t, u32::MAX), t.len());
        assert_eq!(byte_to_cp(t, 1000), 3);
        assert_eq!(byte_to_cp(t, usize::MAX), 3);
        // cursor past end clamps to len (6), so one cp back is 'b' (5..6)
        assert_eq!(span_to_bytes(t, 99, 1, 1), (1, 0));
    }
}
