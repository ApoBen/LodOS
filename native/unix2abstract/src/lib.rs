// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
//! The shim itself is `unix2abstract.c`, built by the scripts with NDK clang.
//! This crate is only a target so the host `cargo clippy -D warnings` gate
//! covers this directory too; it exports nothing.
