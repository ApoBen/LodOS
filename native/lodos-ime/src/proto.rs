// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
//! Wire codec for the IME bridge (docs/design/ime-bridge.md, D29).
//!
//! One command per line, fields separated by single spaces. Text payloads are
//! standard Base64 (with padding) of UTF-8 bytes. Counts and offsets are
//! nonnegative Unicode code point numbers.

use base64::{engine::general_purpose::STANDARD, Engine as _};
use std::fmt;

/// Android IME purpose requested by the guest (`show <purpose>`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum Purpose {
    #[default]
    Normal,
    Digits,
    Email,
    Url,
    Password,
}

/// Key names accepted by `key <name>`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum KeyName {
    Enter,
    BackSpace,
    Tab,
    Left,
    Right,
    Escape,
}

/// Commands sent by the Android app to the guest.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum AppMsg {
    Hello(u32),
    Commit(String),
    /// Composing text and cursor (code point offset into the text).
    Preedit(String, u32),
    /// Code point counts to delete before and after the cursor.
    Delete(u32, u32),
    Key(KeyName),
}

/// Commands sent by the guest to the Android app.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum GuestMsg {
    Hello(u32),
    Show(Purpose),
    Hide,
    /// Surrounding text, cursor and anchor (code point offsets).
    Surrounding(String, u32, u32),
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ProtoError {
    Empty,
    UnknownCommand(String),
    FieldCount { cmd: &'static str, got: usize },
    BadNumber(String),
    BadBase64,
    BadUtf8,
    UnknownPurpose(String),
    UnknownKey(String),
}

impl fmt::Display for ProtoError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            ProtoError::Empty => write!(f, "empty line"),
            ProtoError::UnknownCommand(c) => write!(f, "unknown command {c:?}"),
            ProtoError::FieldCount { cmd, got } => write!(f, "{cmd}: wrong field count {got}"),
            ProtoError::BadNumber(s) => write!(f, "bad count {s:?}"),
            ProtoError::BadBase64 => write!(f, "bad base64 payload"),
            ProtoError::BadUtf8 => write!(f, "payload is not UTF-8"),
            ProtoError::UnknownPurpose(s) => write!(f, "unknown purpose {s:?}"),
            ProtoError::UnknownKey(s) => write!(f, "unknown key {s:?}"),
        }
    }
}

impl std::error::Error for ProtoError {}

type Result<T> = std::result::Result<T, ProtoError>;

fn expect_len(cmd: &'static str, parts: &[&str], n: usize) -> Result<()> {
    if parts.len() == n {
        Ok(())
    } else {
        Err(ProtoError::FieldCount {
            cmd,
            got: parts.len() - 1,
        })
    }
}

/// Strict unsigned decimal: ASCII digits only, must fit in u32.
fn parse_count(s: &str) -> Result<u32> {
    if s.is_empty() || !s.bytes().all(|b| b.is_ascii_digit()) {
        return Err(ProtoError::BadNumber(s.to_owned()));
    }
    s.parse::<u32>()
        .map_err(|_| ProtoError::BadNumber(s.to_owned()))
}

fn parse_text(s: &str) -> Result<String> {
    let bytes = STANDARD.decode(s).map_err(|_| ProtoError::BadBase64)?;
    String::from_utf8(bytes).map_err(|_| ProtoError::BadUtf8)
}

fn encode_text(s: &str) -> String {
    STANDARD.encode(s.as_bytes())
}

fn parse_key(s: &str) -> Result<KeyName> {
    Ok(match s {
        "Enter" => KeyName::Enter,
        "BackSpace" => KeyName::BackSpace,
        "Tab" => KeyName::Tab,
        "Left" => KeyName::Left,
        "Right" => KeyName::Right,
        "Escape" => KeyName::Escape,
        _ => return Err(ProtoError::UnknownKey(s.to_owned())),
    })
}

fn key_name(k: KeyName) -> &'static str {
    match k {
        KeyName::Enter => "Enter",
        KeyName::BackSpace => "BackSpace",
        KeyName::Tab => "Tab",
        KeyName::Left => "Left",
        KeyName::Right => "Right",
        KeyName::Escape => "Escape",
    }
}

fn parse_purpose(s: &str) -> Result<Purpose> {
    Ok(match s {
        "normal" => Purpose::Normal,
        "digits" => Purpose::Digits,
        "email" => Purpose::Email,
        "url" => Purpose::Url,
        "password" => Purpose::Password,
        _ => return Err(ProtoError::UnknownPurpose(s.to_owned())),
    })
}

fn purpose_name(p: Purpose) -> &'static str {
    match p {
        Purpose::Normal => "normal",
        Purpose::Digits => "digits",
        Purpose::Email => "email",
        Purpose::Url => "url",
        Purpose::Password => "password",
    }
}

fn split(line: &str) -> Result<Vec<&str>> {
    if line.is_empty() {
        return Err(ProtoError::Empty);
    }
    Ok(line.split(' ').collect())
}

/// Decode one app-to-guest line (no newline terminator).
pub fn decode_app(line: &str) -> Result<AppMsg> {
    let p = split(line)?;
    match p[0] {
        "commit" => {
            expect_len("commit", &p, 2)?;
            Ok(AppMsg::Commit(parse_text(p[1])?))
        }
        "preedit" => {
            expect_len("preedit", &p, 3)?;
            Ok(AppMsg::Preedit(parse_text(p[1])?, parse_count(p[2])?))
        }
        "delete" => {
            expect_len("delete", &p, 3)?;
            Ok(AppMsg::Delete(parse_count(p[1])?, parse_count(p[2])?))
        }
        "key" => {
            expect_len("key", &p, 2)?;
            Ok(AppMsg::Key(parse_key(p[1])?))
        }
        "hello" => {
            expect_len("hello", &p, 2)?;
            Ok(AppMsg::Hello(parse_count(p[1])?))
        }
        other => Err(ProtoError::UnknownCommand(other.to_owned())),
    }
}

/// Decode one guest-to-app line (no newline terminator).
pub fn decode_guest(line: &str) -> Result<GuestMsg> {
    let p = split(line)?;
    match p[0] {
        "show" => {
            expect_len("show", &p, 2)?;
            Ok(GuestMsg::Show(parse_purpose(p[1])?))
        }
        "hide" => {
            expect_len("hide", &p, 1)?;
            Ok(GuestMsg::Hide)
        }
        "surrounding" => {
            expect_len("surrounding", &p, 4)?;
            Ok(GuestMsg::Surrounding(
                parse_text(p[1])?,
                parse_count(p[2])?,
                parse_count(p[3])?,
            ))
        }
        "hello" => {
            expect_len("hello", &p, 2)?;
            Ok(GuestMsg::Hello(parse_count(p[1])?))
        }
        other => Err(ProtoError::UnknownCommand(other.to_owned())),
    }
}

/// Encode an app-to-guest message as a line without newline terminator.
pub fn encode_app(m: &AppMsg) -> String {
    match m {
        AppMsg::Hello(v) => format!("hello {v}"),
        AppMsg::Commit(t) => format!("commit {}", encode_text(t)),
        AppMsg::Preedit(t, c) => format!("preedit {} {c}", encode_text(t)),
        AppMsg::Delete(b, a) => format!("delete {b} {a}"),
        AppMsg::Key(k) => format!("key {}", key_name(*k)),
    }
}

/// Encode a guest-to-app message as a line without newline terminator.
pub fn encode_guest(m: &GuestMsg) -> String {
    match m {
        GuestMsg::Hello(v) => format!("hello {v}"),
        GuestMsg::Show(p) => format!("show {}", purpose_name(*p)),
        GuestMsg::Hide => "hide".to_owned(),
        GuestMsg::Surrounding(t, c, a) => format!("surrounding {} {c} {a}", encode_text(t)),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const VECTORS: &str = include_str!("../../../docs/design/ime-vectors.txt");

    #[test]
    fn vectors_match() {
        let mut n = 0;
        for row in VECTORS.lines().filter(|l| !l.is_empty()) {
            let (line, expected) = row.split_once('\t').expect("row has TAB");
            n += 1;
            if expected == "ERR" {
                assert!(decode_app(line).is_err(), "app accepted {line:?}");
                assert!(decode_guest(line).is_err(), "guest accepted {line:?}");
            } else if let Some(exp) = expected.strip_prefix("app:") {
                let m = decode_app(line).unwrap_or_else(|e| panic!("{line:?}: {e}"));
                assert_eq!(format!("{m:?}"), exp, "{line:?}");
                assert_eq!(encode_app(&m), line, "re-encode {line:?}");
            } else if let Some(exp) = expected.strip_prefix("guest:") {
                let m = decode_guest(line).unwrap_or_else(|e| panic!("{line:?}: {e}"));
                assert_eq!(format!("{m:?}"), exp, "{line:?}");
                assert_eq!(encode_guest(&m), line, "re-encode {line:?}");
            } else {
                panic!("bad expected column {expected:?}");
            }
        }
        assert!(n >= 18, "only {n} rows");
    }

    #[test]
    fn commit_unicode_roundtrip() {
        let m = AppMsg::Commit("ğşıİ".to_owned());
        assert_eq!(decode_app(&encode_app(&m)), Ok(m));
    }

    #[test]
    fn commit_turkish_chars_full_path() {
        // "ğüşıöçİ" (T495): wire round-trip AND the text.rs cp/byte math the
        // commit-text path relies on must stay exact for all 8 code points.
        let t = "ğüşıöçİ";
        use crate::text::{byte_to_cp, cp_to_byte, span_to_bytes};
        let m = AppMsg::Commit(t.to_owned());
        let line = encode_app(&m);
        assert_eq!(line, format!("commit {}", STANDARD.encode(t.as_bytes())));
        assert_eq!(decode_app(&line), Ok(m));
        // every code point index maps back, and byte offsets are consistent
        assert_eq!(cp_to_byte(t, 0), 0);
        for cp in 0..t.chars().count() as u32 {
            let b = cp_to_byte(t, cp);
            assert_eq!(byte_to_cp(t, b), cp);
        }
        assert_eq!(cp_to_byte(t, t.chars().count() as u32), t.len());
        // cursor mid-text: delete-all-around span must equal the whole text
        let cur = cp_to_byte(t, 4); // cursor after "ğüşı"
        assert_eq!(span_to_bytes(t, cur, 4, 4), (8, 6));
    }

    #[test]
    fn empty_commit_roundtrip() {
        let m = AppMsg::Commit(String::new());
        let line = encode_app(&m);
        assert_eq!(line, "commit ");
        assert_eq!(decode_app(&line), Ok(m));
    }

    #[test]
    fn rejects_bad_numbers() {
        assert!(matches!(
            decode_app("delete +1 0"),
            Err(ProtoError::BadNumber(_))
        ));
        assert!(matches!(
            decode_app("delete 4294967296 0"),
            Err(ProtoError::BadNumber(_))
        ));
        assert!(matches!(
            decode_app("hello -1"),
            Err(ProtoError::BadNumber(_))
        ));
    }

    #[test]
    fn rejects_field_count() {
        assert_eq!(
            decode_app("delete 1"),
            Err(ProtoError::FieldCount {
                cmd: "delete",
                got: 1
            })
        );
        assert_eq!(
            decode_guest("hide now"),
            Err(ProtoError::FieldCount {
                cmd: "hide",
                got: 1
            })
        );
    }

    #[test]
    fn rejects_empty_and_unknown() {
        assert_eq!(decode_app(""), Err(ProtoError::Empty));
        assert!(matches!(
            decode_guest("commit AA=="),
            Err(ProtoError::UnknownCommand(_))
        ));
    }

    #[test]
    fn rejects_bad_purpose_and_key() {
        assert!(matches!(
            decode_guest("show Normal"),
            Err(ProtoError::UnknownPurpose(_))
        ));
        assert!(matches!(
            decode_app("key space"),
            Err(ProtoError::UnknownKey(_))
        ));
    }

    #[test]
    fn proto_key_name_parse_roundtrip_all() {
        for k in [
            KeyName::Enter,
            KeyName::BackSpace,
            KeyName::Tab,
            KeyName::Left,
            KeyName::Right,
            KeyName::Escape,
        ] {
            assert_eq!(parse_key(key_name(k)), Ok(k), "{k:?}");
        }
    }

    #[test]
    fn proto_purpose_name_parse_roundtrip_all() {
        for p in [
            Purpose::Normal,
            Purpose::Digits,
            Purpose::Email,
            Purpose::Url,
            Purpose::Password,
        ] {
            assert_eq!(parse_purpose(purpose_name(p)), Ok(p), "{p:?}");
        }
        assert!(matches!(
            parse_purpose("bogus"),
            Err(ProtoError::UnknownPurpose(_))
        ));
    }
}
