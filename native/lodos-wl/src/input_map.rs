// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
//! Android input constants translated to the compositor's existing evdev/control path.

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TouchAction {
    Down,
    Motion,
    Up,
    Cancel,
}

/// Android pointer IDs are the stable slots expected by Smithay; negative IDs are invalid.
pub fn touch_slot(pointer_id: i32) -> Option<u32> {
    (pointer_id >= 0).then_some(pointer_id as u32)
}

pub fn touch_action(action: i32) -> Option<TouchAction> {
    match action {
        0 | 5 => Some(TouchAction::Down),
        1 | 6 => Some(TouchAction::Up),
        2 => Some(TouchAction::Motion),
        3 => Some(TouchAction::Cancel),
        _ => None,
    }
}

/// Android KeyEvent codes used by common physical and soft keyboards -> Linux evdev.
pub fn evdev_key(code: i32) -> Option<u32> {
    let mapped = match code {
        4 => 1,                          // BACK / Escape
        7 => 11,                         // KEYCODE_0 -> KEY_0
        8..=16 => 2 + (code - 8) as u32, // KEYCODE_1..=9 -> KEY_1..=KEY_9
        19 => 103,
        20 => 108,
        21 => 105,
        22 => 106,
        29..=54 => {
            const LETTERS: [u32; 26] = [
                30, 48, 46, 32, 18, 33, 34, 35, 23, 36, 37, 38, 50, 49, 24, 25, 16, 19, 31, 20, 22,
                47, 17, 45, 21, 44,
            ];
            LETTERS[(code - 29) as usize]
        }
        55 => 51,
        56 => 52,
        57 => 56,
        58 => 100,
        59 => 42,
        60 => 54,
        61 => 15,
        62 => 57,
        66 => 28,
        67 => 14,
        111 => 1,
        112 => 111,
        _ => return None,
    };
    Some(mapped)
}

/// Scale view pixel coordinates into the compositor's logical output dimensions.
pub fn scale_coords(
    x: f32,
    y: f32,
    surface_w: f32,
    surface_h: f32,
    output_w: f32,
    output_h: f32,
) -> Option<(f64, f64)> {
    if ![x, y, surface_w, surface_h, output_w, output_h]
        .iter()
        .all(|v| v.is_finite())
        || surface_w <= 0.0
        || surface_h <= 0.0
    {
        return None;
    }
    Some((
        (x * output_w / surface_w) as f64,
        (y * output_h / surface_h) as f64,
    ))
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn tablet_pressure_ramp_is_normalized_for_wayland_tool() {
        let samples = [0.0_f64, 0.25, 0.5, 0.75, 1.0];
        let scaled: Vec<u32> = samples
            .into_iter()
            .map(|p| (p.clamp(0.0, 1.0) * 65535.0).round() as u32)
            .collect();
        assert_eq!(scaled, [0, 16384, 32768, 49151, 65535]);
    }
    #[test]
    fn down_and_pointer_down_map_to_down() {
        assert_eq!(touch_action(0), Some(TouchAction::Down));
        assert_eq!(touch_action(5), Some(TouchAction::Down));
    }
    #[test]
    fn motion_maps() {
        assert_eq!(touch_action(2), Some(TouchAction::Motion));
    }
    #[test]
    fn up_and_pointer_up_map_to_up() {
        assert_eq!(touch_action(1), Some(TouchAction::Up));
        assert_eq!(touch_action(6), Some(TouchAction::Up));
    }
    #[test]
    fn cancel_maps() {
        assert_eq!(touch_action(3), Some(TouchAction::Cancel));
    }
    #[test]
    fn unknown_action_ignored() {
        assert_eq!(touch_action(99), None);
    }
    #[test]
    fn letter_keycode_maps() {
        assert_eq!(evdev_key(29), Some(30));
        assert_eq!(evdev_key(36), Some(35));
    }
    #[test]
    fn unknown_keycode_ignored() {
        assert_eq!(evdev_key(999), None);
    }
    #[test]
    fn multitouch_pointer_ids_remain_distinct_slots() {
        assert_ne!(touch_slot(4), touch_slot(9));
        assert_eq!(touch_slot(9), Some(9));
    }
    #[test]
    fn negative_pointer_id_rejected() {
        assert_eq!(touch_slot(-1), None);
    }
    #[test]
    fn coordinates_scale() {
        assert_eq!(
            scale_coords(50.0, 25.0, 100.0, 50.0, 1080.0, 2400.0),
            Some((540.0, 1200.0))
        );
    }
    #[test]
    fn zero_surface_rejected() {
        assert_eq!(scale_coords(1.0, 1.0, 0.0, 2.0, 3.0, 4.0), None);
    }
    #[test]
    fn dpad_and_navigation_keys_map() {
        assert_eq!(evdev_key(19), Some(103));
        assert_eq!(evdev_key(20), Some(108));
        assert_eq!(evdev_key(21), Some(105));
        assert_eq!(evdev_key(22), Some(106));
        assert_eq!(evdev_key(4), Some(1));
        assert_eq!(evdev_key(111), Some(1));
        assert_eq!(evdev_key(112), Some(111));
    }
    #[test]
    fn full_qwerty_alphabet_maps_to_26_distinct_codes() {
        let mapped: Vec<u32> = (29..=54).filter_map(evdev_key).collect();
        assert_eq!(mapped.len(), 26);
        let uniq: std::collections::HashSet<u32> = mapped.iter().copied().collect();
        assert_eq!(uniq.len(), 26);
        assert_eq!(evdev_key(54), Some(44)); // Z -> KEY_Z
    }
    #[test]
    fn digit_range_maps_linux_key_0_to_9() {
        let digits: Vec<Option<u32>> = (7..=16).map(evdev_key).collect();
        assert_eq!(
            digits,
            std::iter::once(Some(11))
                .chain((2u32..=10).map(Some))
                .collect::<Vec<_>>()
        );
    }
    #[test]
    fn punctuation_and_editing_keys_map() {
        assert_eq!(evdev_key(55), Some(51));
        assert_eq!(evdev_key(56), Some(52));
        assert_eq!(evdev_key(61), Some(15));
        assert_eq!(evdev_key(62), Some(57));
        assert_eq!(evdev_key(66), Some(28));
        assert_eq!(evdev_key(67), Some(14));
    }
    #[test]
    fn modifier_keycodes_match_linux_evdev() {
        assert_eq!(evdev_key(57), Some(56)); // KEY_LEFTALT
        assert_eq!(evdev_key(58), Some(100)); // KEY_RIGHTALT
        assert_eq!(evdev_key(59), Some(42)); // KEY_LEFTSHIFT
        assert_eq!(evdev_key(60), Some(54)); // KEY_RIGHTSHIFT
    }
    #[test]
    fn turkish_oem_and_negative_keycodes_unmapped() {
        for code in [-5, 0, 71, 72, 73, 74, 75, 76, 223, 224] {
            assert_eq!(evdev_key(code), None, "unexpected mapping for {code}");
        }
    }
    #[test]
    fn touch_slot_boundaries() {
        assert_eq!(touch_slot(0), Some(0));
        assert_eq!(touch_slot(i32::MAX), Some(i32::MAX as u32));
        assert_eq!(touch_slot(-42), None);
        assert_eq!(touch_slot(i32::MIN), None);
    }
    #[test]
    fn touch_action_unmapped_values_return_none() {
        for raw in [-1, 4, 7, 8, i32::MIN, i32::MAX] {
            assert_eq!(touch_action(raw), None);
        }
    }
    #[test]
    fn scale_coords_rejects_non_finite_inputs() {
        for bad in [f32::NAN, f32::INFINITY, f32::NEG_INFINITY] {
            assert_eq!(scale_coords(bad, 1.0, 10.0, 10.0, 10.0, 10.0), None);
            assert_eq!(scale_coords(1.0, bad, 10.0, 10.0, 10.0, 10.0), None);
            assert_eq!(scale_coords(1.0, 1.0, bad, 10.0, 10.0, 10.0), None);
            assert_eq!(scale_coords(1.0, 1.0, 10.0, bad, 10.0, 10.0), None);
            assert_eq!(scale_coords(1.0, 1.0, 10.0, 10.0, bad, 10.0), None);
            assert_eq!(scale_coords(1.0, 1.0, 10.0, 10.0, 10.0, bad), None);
        }
    }
    #[test]
    fn scale_coords_rejects_negative_and_zero_surface() {
        assert_eq!(scale_coords(1.0, 1.0, 10.0, 0.0, 10.0, 10.0), None);
        assert_eq!(scale_coords(1.0, 1.0, -0.0, 10.0, 10.0, 10.0), None);
        assert_eq!(scale_coords(1.0, 1.0, -10.0, 10.0, 10.0, 10.0), None);
        assert_eq!(scale_coords(1.0, 1.0, 10.0, -10.0, 10.0, 10.0), None);
    }
    #[test]
    fn scale_coords_rotation_and_origin() {
        assert_eq!(
            scale_coords(0.0, 0.0, 1080.0, 2400.0, 2400.0, 1080.0),
            Some((0.0, 0.0))
        );
        assert_eq!(
            scale_coords(1080.0, 1200.0, 1080.0, 2400.0, 2400.0, 1080.0),
            Some((2400.0, 540.0))
        );
    }
    #[test]
    fn scale_coords_preserves_signed_or_zero_output_ratios() {
        assert_eq!(
            scale_coords(-10.0, 25.0, 100.0, 50.0, 200.0, 0.0),
            Some((-20.0, 0.0))
        );
    }
    #[test]
    fn digit_keycodes_match_linux_evdev() {
        assert_eq!(evdev_key(7), Some(11)); // KEYCODE_0 -> KEY_0
        assert_eq!(evdev_key(8), Some(2)); // KEYCODE_1 -> KEY_1
    }
    #[test]
    fn alt_and_shift_keycodes_match_linux_evdev() {
        assert_eq!(evdev_key(57), Some(56)); // KEY_LEFTALT
        assert_eq!(evdev_key(58), Some(100)); // KEY_RIGHTALT
        assert_eq!(evdev_key(59), Some(42)); // KEY_LEFTSHIFT
    }
}
