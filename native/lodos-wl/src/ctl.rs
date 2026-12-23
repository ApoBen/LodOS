// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
//! Runtime control socket (headless only, T042): `LODOS_WL_CTL=<path>` -> AF_UNIX stream listener.
//! `LODOS_WL_CTL=@<name>` binds an abstract socket instead (Android: the shell uid may not bind
//! filesystem AF_UNIX paths under /data/local/tmp, T192 a2); reach it with `adb forward ... localabstract:<name>`.
//!
//! Line protocol (one command per `\n`-terminated line, ASCII, space separated; reply per line
//! `ok\n` or `err <reason>\n`, sent after the command was applied inside the event loop):
//!
//! ```text
//! touch down   <slot> <x> <y>
//! touch motion <slot> <x> <y>
//! touch up     <slot> [<x> <y>]     (x y ignored)
//! touch cancel
//! ptr move <x> <y>
//! btn <evdev-button-code> 0|1       (e.g. BTN_LEFT=272)
//! key <evdev-key-code> 0|1          (e.g. KEY_ENTER=28)
//! dump <path.ppm>                   (framebuffer -> binary PPM, reply after write)
//! resize <w> <h>                    (host window size, as after an Android rotation)
//! rotation                          (reply `ok <n>`: taken rotate request, 0 none 1 portrait 2 landscape)
//! ping                              (no-op, ok)
//! toplevels                         (reply `ok <n>`: mapped xdg_toplevels of all clients, T050;
//!                                    nested phoc = 1 — its app windows are not visible here)
//! ```
//! Coordinates are host output logical pixels (floats accepted). Empty lines / `#` comments ignored.

use std::{
    io::{Read, Write},
    os::unix::net::{UnixListener, UnixStream},
    path::{Path, PathBuf},
};

use smithay::reexports::calloop::{
    generic::Generic, Interest, LoopHandle, Mode as CMode, PostAction,
};

use crate::{log_msg, App, ControlMsg};

/// Parses one protocol line. `Ok(None)` = blank/comment, `Ok(Some(None))` never; `ping` maps to `PingClients`-less no-op.
pub fn parse_ctl_line(line: &str) -> Result<Option<CtlCmd>, String> {
    let line = line.trim();
    if line.is_empty() || line.starts_with('#') {
        return Ok(None);
    }
    let t: Vec<&str> = line.split_whitespace().collect();
    let f = |i: usize| -> Result<f64, String> {
        let s = t.get(i).ok_or_else(|| format!("missing arg {i}"))?;
        let v: f64 = s.parse().map_err(|_| format!("bad number '{s}'"))?;
        if v.is_finite() {
            Ok(v)
        } else {
            Err(format!("bad number '{s}'"))
        }
    };
    let u = |i: usize| -> Result<u32, String> {
        let s = t.get(i).ok_or_else(|| format!("missing arg {i}"))?;
        s.parse().map_err(|_| format!("bad uint '{s}'"))
    };
    let state = |i: usize| -> Result<bool, String> {
        match t.get(i).copied() {
            Some("1") => Ok(true),
            Some("0") => Ok(false),
            other => Err(format!("state must be 0|1, got {other:?}")),
        }
    };
    let argc = |n: usize| -> Result<(), String> {
        if t.len() == n {
            Ok(())
        } else {
            Err(format!("'{}' expects {} args", t[0], n - 1))
        }
    };
    let msg = match (t[0], t.get(1).copied()) {
        ("touch", Some("down")) => {
            argc(5)?;
            ControlMsg::TouchDown {
                slot: u(2)?,
                x: f(3)?,
                y: f(4)?,
            }
        }
        ("touch", Some("motion")) => {
            argc(5)?;
            ControlMsg::TouchMotion {
                slot: u(2)?,
                x: f(3)?,
                y: f(4)?,
            }
        }
        ("touch", Some("up")) => {
            if t.len() != 3 && t.len() != 5 {
                return Err("'touch up' expects slot [x y]".into());
            }
            ControlMsg::TouchUp { slot: u(2)? }
        }
        ("touch", Some("cancel")) => {
            argc(2)?;
            ControlMsg::TouchCancel
        }
        ("ptr", Some("move")) => {
            argc(4)?;
            ControlMsg::PointerMotion { x: f(2)?, y: f(3)? }
        }
        ("btn", _) => {
            argc(3)?;
            ControlMsg::PointerButton {
                button: u(1)?,
                pressed: state(2)?,
            }
        }
        ("key", _) => {
            argc(3)?;
            ControlMsg::Key {
                evdev_code: u(1)?,
                pressed: state(2)?,
            }
        }
        ("dump", _) => {
            // path may contain spaces: take the rest of the line
            let p = line[4..].trim();
            if p.is_empty() {
                return Err("'dump' expects a path".into());
            }
            ControlMsg::DumpPpm(PathBuf::from(p))
        }
        ("resize", _) => {
            argc(3)?;
            ControlMsg::ResizeOutput {
                width: u(1)? as i32,
                height: u(2)? as i32,
            }
        }
        ("rotation", None) => return Ok(Some(CtlCmd::Rotation)),
        ("ping", None) => return Ok(Some(CtlCmd::Nop)),
        ("toplevels", None) => return Ok(Some(CtlCmd::Toplevels)),
        _ => return Err(format!("unknown command '{line}'")),
    };
    Ok(Some(CtlCmd::Msg(msg)))
}

/// Parsed control command.
#[derive(Debug, Clone)]
pub enum CtlCmd {
    Msg(ControlMsg),
    Nop,
    /// query: count of mapped toplevels (reply `ok <n>`)
    Toplevels,
    /// query: take the pending rotate request (reply `ok <n>`)
    Rotation,
}

/// Binds `path` and registers the listener + per-connection line readers on the event loop.
pub(crate) fn insert_ctl_listener(
    handle: &LoopHandle<'static, App>,
    path: &Path,
) -> Result<(), String> {
    let listener = match path.to_str().and_then(|p| p.strip_prefix('@')) {
        Some(name) => {
            #[cfg(target_os = "android")]
            {
                use std::os::android::net::SocketAddrExt;
                std::os::unix::net::SocketAddr::from_abstract_name(name.as_bytes())
                    .and_then(|a| UnixListener::bind_addr(&a))
                    .map_err(|e| format!("ctl bind @{name}: {e}"))?
            }
            #[cfg(not(target_os = "android"))]
            {
                return Err(format!("ctl bind @{name}: abstract names need android"));
            }
        }
        None => {
            let _ = std::fs::remove_file(path);
            UnixListener::bind(path).map_err(|e| format!("ctl bind {}: {e}", path.display()))?
        }
    };
    listener
        .set_nonblocking(true)
        .map_err(|e| format!("ctl nonblock: {e}"))?;
    log_msg(&format!("lodos-wl: control socket on {}", path.display()));
    let h = handle.clone();
    handle
        .insert_source(
            Generic::new(listener, Interest::READ, CMode::Level),
            move |_, l, _| {
                loop {
                    match l.accept() {
                        Ok((stream, _)) => {
                            if let Err(e) = add_conn(&h, stream) {
                                log_msg(&format!("lodos-wl: ctl conn: {e}"));
                            }
                        }
                        Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => break,
                        Err(e) => return Err(e),
                    }
                }
                Ok(PostAction::Continue)
            },
        )
        .map_err(|e| format!("insert ctl listener: {e}"))?;
    Ok(())
}

fn add_conn(h: &LoopHandle<'static, App>, stream: UnixStream) -> Result<(), String> {
    stream.set_nonblocking(true).map_err(|e| e.to_string())?;
    let mut buf: Vec<u8> = Vec::new();
    h.insert_source(
        Generic::new(stream, Interest::READ, CMode::Level),
        move |_, s, app| {
            let mut r: &UnixStream = s;
            let mut tmp = [0u8; 4096];
            let mut eof = false;
            loop {
                match r.read(&mut tmp) {
                    Ok(0) => {
                        eof = true;
                        break;
                    }
                    Ok(n) => buf.extend_from_slice(&tmp[..n]),
                    Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => break,
                    Err(e) if e.kind() == std::io::ErrorKind::Interrupted => continue,
                    Err(_) => {
                        eof = true;
                        break;
                    }
                }
            }
            let mut out = Vec::new();
            while let Some(nl) = buf.iter().position(|&b| b == b'\n') {
                let line: Vec<u8> = buf.drain(..=nl).collect();
                let line = String::from_utf8_lossy(&line);
                match parse_ctl_line(&line) {
                    Ok(None) => continue,
                    Ok(Some(CtlCmd::Nop)) => out.extend_from_slice(b"ok\n"),
                    Ok(Some(CtlCmd::Toplevels)) => out.extend_from_slice(
                        format!("ok {}\n", app.mapped_toplevel_count()).as_bytes(),
                    ),
                    Ok(Some(CtlCmd::Rotation)) => {
                        let n = crate::wait_orientation_request(std::time::Duration::ZERO);
                        out.extend_from_slice(format!("ok {n}\n").as_bytes());
                    }
                    Ok(Some(CtlCmd::Msg(m))) => {
                        app.handle_control(m);
                        out.extend_from_slice(b"ok\n");
                    }
                    Err(e) => out.extend_from_slice(format!("err {e}\n").as_bytes()),
                }
            }
            if !out.is_empty() {
                // replies are tiny; a blocking-ish retry on EAGAIN is fine
                let mut w: &UnixStream = s;
                let mut off = 0;
                while off < out.len() {
                    match w.write(&out[off..]) {
                        Ok(n) => off += n,
                        Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => {
                            std::thread::yield_now()
                        }
                        Err(_) => {
                            eof = true;
                            break;
                        }
                    }
                }
            }
            Ok(if eof {
                PostAction::Remove
            } else {
                PostAction::Continue
            })
        },
    )
    .map_err(|e| format!("insert ctl conn: {e}"))?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ctl_protocol_parser() {
        let m = |s: &str| match parse_ctl_line(s) {
            Ok(Some(CtlCmd::Msg(m))) => m,
            other => panic!("{s}: {other:?}"),
        };
        assert!(
            matches!(m("touch down 0 360 1590\n"), ControlMsg::TouchDown { slot: 0, x, y } if x == 360.0 && y == 1590.0)
        );
        assert!(
            matches!(m("touch motion 1 1.5 2.25"), ControlMsg::TouchMotion { slot: 1, x, y } if x == 1.5 && y == 2.25)
        );
        assert!(matches!(m("touch up 0"), ControlMsg::TouchUp { slot: 0 }));
        assert!(matches!(
            m("touch up 0 10 20"),
            ControlMsg::TouchUp { slot: 0 }
        ));
        assert!(matches!(m("touch cancel"), ControlMsg::TouchCancel));
        assert!(
            matches!(m("ptr move 10 20"), ControlMsg::PointerMotion { x, y } if x == 10.0 && y == 20.0)
        );
        assert!(matches!(
            m("btn 272 1"),
            ControlMsg::PointerButton {
                button: 272,
                pressed: true
            }
        ));
        assert!(matches!(
            m("key 28 0"),
            ControlMsg::Key {
                evdev_code: 28,
                pressed: false
            }
        ));
        assert!(
            matches!(m("dump /tmp/a b.ppm"), ControlMsg::DumpPpm(p) if p == Path::new("/tmp/a b.ppm"))
        );
        assert!(matches!(parse_ctl_line("ping"), Ok(Some(CtlCmd::Nop))));
        assert!(matches!(
            parse_ctl_line("toplevels\n"),
            Ok(Some(CtlCmd::Toplevels))
        ));
        assert!(matches!(parse_ctl_line("  # c"), Ok(None)));
        assert!(matches!(parse_ctl_line(""), Ok(None)));
        for bad in [
            "touch down 0 1",
            "touch down x 1 2",
            "btn 272 2",
            "key 28",
            "dump",
            "frob",
            "touch",
            "ptr move 1 nan",
            "touch up",
            "toplevels 1",
        ] {
            assert!(parse_ctl_line(bad).is_err(), "should reject: {bad}");
        }
    }

    #[test]
    fn ctl_ignores_whitespace_and_comments() {
        for empty in ["", "   ", "\t\r\n", "# leading", "   # indented comment\n"] {
            assert!(
                matches!(parse_ctl_line(empty), Ok(None)),
                "expected None for {empty:?}"
            );
        }
    }

    #[test]
    fn ctl_parses_tabs_and_crlf() {
        assert!(matches!(
            parse_ctl_line("\ttouch\t down   2   10.5\t 20.25\r\n"),
            Ok(Some(CtlCmd::Msg(ControlMsg::TouchDown { slot: 2, x, y })))
                if (x - 10.5).abs() < 1e-9 && (y - 20.25).abs() < 1e-9
        ));
    }

    #[test]
    fn ctl_dump_preserves_spaces_and_unicode() {
        assert!(matches!(
            parse_ctl_line("  dump   /tmp/ğüşıöç screen shot.ppm  \n"),
            Ok(Some(CtlCmd::Msg(ControlMsg::DumpPpm(p))))
                if p == Path::new("/tmp/ğüşıöç screen shot.ppm")
        ));
        assert!(parse_ctl_line("dump   \t ").is_err());
    }

    #[test]
    fn ctl_accepts_negative_float_coords() {
        assert!(matches!(
            parse_ctl_line("touch motion 0 -12.5 0.0"),
            Ok(Some(CtlCmd::Msg(ControlMsg::TouchMotion { slot: 0, x, y })))
                if x == -12.5 && y == 0.0
        ));
        assert!(matches!(
            parse_ctl_line("ptr move -1.0 -2.5"),
            Ok(Some(CtlCmd::Msg(ControlMsg::PointerMotion { x, y })))
                if x == -1.0 && y == -2.5
        ));
    }

    #[test]
    fn ctl_touch_up_arity_and_ignored_xy() {
        assert!(matches!(
            parse_ctl_line("touch up 3 foo bar"),
            Ok(Some(CtlCmd::Msg(ControlMsg::TouchUp { slot: 3 })))
        ));
        assert!(parse_ctl_line("touch up 3 10").is_err());
        assert!(parse_ctl_line("touch up 3 10 20 30").is_err());
        assert!(parse_ctl_line("touch cancel extra").is_err());
    }

    #[test]
    fn ctl_rejects_unknown_subcommands() {
        for bad in ["touch hover 0 1 2", "ptr", "ptr click 272", "touch\n"] {
            assert!(parse_ctl_line(bad).is_err(), "expected err for {bad:?}");
        }
    }

    #[test]
    fn ctl_state_requires_exact_zero_or_one() {
        assert!(matches!(
            parse_ctl_line("btn 272 0"),
            Ok(Some(CtlCmd::Msg(ControlMsg::PointerButton {
                button: 272,
                pressed: false
            })))
        ));
        assert!(matches!(
            parse_ctl_line("key 30 1"),
            Ok(Some(CtlCmd::Msg(ControlMsg::Key {
                evdev_code: 30,
                pressed: true
            })))
        ));
        for bad in ["btn 272 true", "btn 272 01", "key 30 -1", "key 30 false"] {
            assert!(parse_ctl_line(bad).is_err(), "expected err for {bad}");
        }
    }

    #[test]
    fn ctl_uint_boundaries() {
        assert!(matches!(
            parse_ctl_line("btn 4294967295 1"),
            Ok(Some(CtlCmd::Msg(ControlMsg::PointerButton {
                button: u32::MAX,
                pressed: true
            })))
        ));
        for bad in [
            "btn 4294967296 1",
            "btn -1 1",
            "key 4294967296 0",
            "touch up -1",
        ] {
            assert!(parse_ctl_line(bad).is_err(), "expected err for {bad}");
        }
    }

    #[test]
    fn ctl_rejects_non_finite_floats() {
        for bad in [
            "touch down 0 inf 1",
            "touch down 0 1 -inf",
            "touch motion 0 NaN 1",
            "ptr move Infinity 0",
        ] {
            assert!(parse_ctl_line(bad).is_err(), "expected err for {bad}");
        }
    }

    #[test]
    fn ctl_ping_and_toplevels_reject_extra_tokens() {
        assert!(matches!(
            parse_ctl_line("  ping  \n"),
            Ok(Some(CtlCmd::Nop))
        ));
        assert!(parse_ctl_line("ping 1").is_err());
        assert!(parse_ctl_line("ping # inline comment").is_err());
        assert!(parse_ctl_line("toplevels extra").is_err());
    }

    #[test]
    fn ctl_rejects_extra_args_on_fixed_arity_commands() {
        for bad in [
            "touch down 0 1 2 3",
            "touch motion 0 1 2 3",
            "ptr move 1 2 3",
            "btn 272 1 0",
            "key 28 1 0",
        ] {
            assert!(parse_ctl_line(bad).is_err(), "expected err for {bad}");
        }
    }
}
