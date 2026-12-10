// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
//! LodOS IME bridge, guest side (docs/design/ime-bridge.md, D29).

pub mod client;
pub mod keys;
pub mod proto;
pub mod text;

#[cfg(any(feature = "wl", test))]
pub mod im;
