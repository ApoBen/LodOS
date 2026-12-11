// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
//! zwp_input_method_v2 binding (feature `wl`).
//!
//! App messages are applied to the compositor's input method; input method
//! events are translated to guest messages for the app. Compositor state
//! (activate/deactivate, content type, surrounding text) is buffered until the
//! `done` event, as the protocol requires.

use crate::client::Client;
use crate::keys;
use crate::proto::{AppMsg, GuestMsg, Purpose};
use crate::text::{byte_to_cp, cp_to_byte, span_to_bytes};
use std::env;
use std::error::Error;
use std::fs::File;
use std::io::Write;
use std::os::fd::{AsFd, FromRawFd, OwnedFd};
use std::sync::mpsc::{Receiver, TryRecvError};
use std::time::{Duration, Instant};

use wayland_client::{
    globals::{registry_queue_init, GlobalListContents},
    protocol::{
        wl_keyboard::{KeyState, KeymapFormat},
        wl_registry,
        wl_seat::WlSeat,
    },
    Connection, Dispatch, EventQueue, Proxy, QueueHandle, WEnum,
};
use wayland_protocols::wp::text_input::zv3::client::zwp_text_input_v3::ContentPurpose;
use wayland_protocols_misc::zwp_input_method_v2::client::{
    zwp_input_method_manager_v2::ZwpInputMethodManagerV2,
    zwp_input_method_v2::{self, ZwpInputMethodV2},
};
use wayland_protocols_misc::zwp_virtual_keyboard_v1::client::{
    zwp_virtual_keyboard_manager_v1::ZwpVirtualKeyboardManagerV1,
    zwp_virtual_keyboard_v1::ZwpVirtualKeyboardV1,
};

const POLL_MS: i32 = 50;

fn log_to_file(text: &str) {
    if let Ok(path) = env::var("LODOS_IME_LOG") {
        if let Ok(mut f) = File::create(&path) {
            let _ = f.write_all(text.as_bytes());
            let _ = f.write_all(b"\n");
            let _ = f.flush();
        }
    }
}

#[derive(Default)]
struct State {
    im: Option<ZwpInputMethodV2>,
    /// Virtual keyboard for key events; `None` if the compositor lacks it.
    vk: Option<ZwpVirtualKeyboardV1>,
    // Pending until `done`.
    pend_active: Option<bool>,
    pend_purpose: Option<Purpose>,
    pend_surrounding: Option<(String, u32, u32)>,
    // Applied state.
    active: bool,
    purpose: Purpose,
    shown: Option<Purpose>,
    /// Surrounding text with cursor/anchor as byte offsets.
    surrounding: Option<(String, u32, u32)>,
    /// Number of `done` events seen; used as the commit serial.
    serial: u32,
    out: Vec<GuestMsg>,
}

fn purpose_of(p: WEnum<ContentPurpose>) -> Purpose {
    match p {
        WEnum::Value(ContentPurpose::Digits)
        | WEnum::Value(ContentPurpose::Number)
        | WEnum::Value(ContentPurpose::Phone)
        | WEnum::Value(ContentPurpose::Pin) => Purpose::Digits,
        WEnum::Value(ContentPurpose::Email) => Purpose::Email,
        WEnum::Value(ContentPurpose::Url) => Purpose::Url,
        WEnum::Value(ContentPurpose::Password) => Purpose::Password,
        _ => Purpose::Normal,
    }
}

impl State {
    fn on_done(&mut self) {
        self.serial = self.serial.wrapping_add(1);
        if let Some(a) = self.pend_active.take() {
            self.active = a;
        }
        if let Some(p) = self.pend_purpose.take() {
            self.purpose = p;
        }
        if let Some(s) = self.pend_surrounding.take() {
            self.surrounding = Some(s);
        }

        if self.active {
            if self.shown != Some(self.purpose) {
                self.out.push(GuestMsg::Show(self.purpose));
                self.shown = Some(self.purpose);
            }
            if let Some((text, cur, anc)) = &self.surrounding {
                let cur_cp = byte_to_cp(text, *cur as usize);
                let anc_cp = byte_to_cp(text, *anc as usize);
                self.out
                    .push(GuestMsg::Surrounding(text.clone(), cur_cp, anc_cp));
            }
        } else if self.shown.take().is_some() {
            self.out.push(GuestMsg::Hide);
        }
    }
}

impl Dispatch<wl_registry::WlRegistry, GlobalListContents> for State {
    fn event(
        _: &mut Self,
        _: &wl_registry::WlRegistry,
        _: wl_registry::Event,
        _: &GlobalListContents,
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
    }
}

impl Dispatch<WlSeat, ()> for State {
    fn event(
        _: &mut Self,
        _: &WlSeat,
        _: <WlSeat as Proxy>::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
    }
}

impl Dispatch<ZwpInputMethodManagerV2, ()> for State {
    fn event(
        _: &mut Self,
        _: &ZwpInputMethodManagerV2,
        _: <ZwpInputMethodManagerV2 as Proxy>::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
    }
}

impl Dispatch<ZwpVirtualKeyboardManagerV1, ()> for State {
    fn event(
        _: &mut Self,
        _: &ZwpVirtualKeyboardManagerV1,
        _: <ZwpVirtualKeyboardManagerV1 as Proxy>::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
    }
}

impl Dispatch<ZwpVirtualKeyboardV1, ()> for State {
    fn event(
        _: &mut Self,
        _: &ZwpVirtualKeyboardV1,
        _: <ZwpVirtualKeyboardV1 as Proxy>::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
    }
}

impl Dispatch<ZwpInputMethodV2, ()> for State {
    fn event(
        state: &mut Self,
        _: &ZwpInputMethodV2,
        event: zwp_input_method_v2::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        use zwp_input_method_v2::Event;
        match event {
            Event::Activate => {
                state.pend_active = Some(true);
                log_to_file("activate");
            }
            Event::Deactivate => {
                state.pend_active = Some(false);
                log_to_file("deactivate");
            }
            Event::ContentType { purpose, .. } => state.pend_purpose = Some(purpose_of(purpose)),
            Event::SurroundingText {
                text,
                cursor,
                anchor,
            } => state.pend_surrounding = Some((text, cursor, anchor)),
            Event::Done => state.on_done(),
            Event::Unavailable => {
                eprintln!("lodos-ime: input method unavailable (another IME is active?)");
            }
            _ => {}
        }
    }
}

/// Upload the xkb keymap to the virtual keyboard through a memfd. The size
/// includes the trailing NUL, as the protocol requires.
fn upload_keymap(vk: &ZwpVirtualKeyboardV1) -> Result<(), Box<dyn Error>> {
    let mut bytes = keys::keymap_text().into_bytes();
    bytes.push(0);
    // SAFETY: the name is a valid NUL-terminated string; the call has no other
    // preconditions.
    let raw = unsafe {
        libc::memfd_create(
            c"lodos-keymap".as_ptr() as *const libc::c_char,
            libc::MFD_CLOEXEC,
        )
    };
    if raw < 0 {
        return Err(std::io::Error::last_os_error().into());
    }
    // SAFETY: memfd_create returned a fresh fd that nothing else owns.
    let mut file = File::from(unsafe { OwnedFd::from_raw_fd(raw) });
    file.write_all(&bytes)?;
    vk.keymap(KeymapFormat::XkbV1 as u32, file.as_fd(), bytes.len() as u32);
    Ok(())
}

/// Apply one app message to the input method. Commit/preedit/delete all end
/// with `commit(serial)`, which is what makes the compositor apply them.
fn apply(st: &State, im: &ZwpInputMethodV2, msg: AppMsg, t0: Instant) {
    match msg {
        AppMsg::Hello(_) => {}
        AppMsg::Commit(t) => {
            im.commit_string(t.clone());
            im.commit(st.serial);
            log_to_file(&format!("im commit_string {} serial={}", t, st.serial));
        }
        AppMsg::Preedit(t, cp) => {
            let b = cp_to_byte(&t, cp) as i32;
            im.set_preedit_string(t, b, b);
            im.commit(st.serial);
        }
        AppMsg::Delete(before, after) => match &st.surrounding {
            Some((text, cur, _)) => {
                let (b, a) = span_to_bytes(text, *cur as usize, before, after);
                im.delete_surrounding_text(b, a);
                im.commit(st.serial);
            }
            None => eprintln!("lodos-ime: delete without surrounding text; dropped"),
        },
        AppMsg::Key(k) => match &st.vk {
            Some(vk) => {
                let code = keys::evdev_code(k);
                let time = t0.elapsed().as_millis() as u32;
                vk.key(time, code, KeyState::Pressed as u32);
                vk.key(time, code, KeyState::Released as u32);
            }
            None => eprintln!("lodos-ime: key {k:?} dropped; no virtual keyboard"),
        },
    }
}

/// Run the Wayland event loop and the socket message pump until the app
/// socket closes or an error occurs.
pub fn run(client: &Client, rx: Receiver<AppMsg>) -> Result<(), Box<dyn Error>> {
    use std::os::fd::AsRawFd;

    let conn = Connection::connect_to_env()?;
    let (globals, mut queue): (_, EventQueue<State>) = registry_queue_init(&conn)?;
    let qh = queue.handle();
    let mut st = State::default();

    let seat: WlSeat = globals.bind(&qh, 1..=9, ())?;
    let mgr: ZwpInputMethodManagerV2 = globals.bind(&qh, 1..=1, ())?;
    st.im = Some(mgr.get_input_method(&seat, &qh, ()));
    match globals.bind::<ZwpVirtualKeyboardManagerV1, _, _>(&qh, 1..=1, ()) {
        Ok(vkm) => {
            let vk = vkm.create_virtual_keyboard(&seat, &qh, ());
            upload_keymap(&vk)?;
            st.vk = Some(vk);
        }
        Err(e) => eprintln!("lodos-ime: no zwp_virtual_keyboard_manager_v1 ({e}); keys dropped"),
    }
    queue.roundtrip(&mut st)?;
    let t0 = Instant::now();

    let fd = conn.as_fd().as_raw_fd();
    loop {
        queue.dispatch_pending(&mut st)?;
        for m in st.out.drain(..) {
            client.send(&m)?;
        }
        conn.flush()?;

        if let Some(guard) = queue.prepare_read() {
            let mut pfd = libc::pollfd {
                fd,
                events: libc::POLLIN,
                revents: 0,
            };
            // SAFETY: pfd is a valid pollfd for the duration of the call.
            let n = unsafe { libc::poll(&mut pfd, 1, POLL_MS) };
            if n > 0 && pfd.revents & libc::POLLIN != 0 {
                guard.read()?;
            } else {
                drop(guard);
            }
        }

        loop {
            match rx.try_recv() {
                Ok(msg) => {
                    if let Some(im) = st.im.clone() {
                        if let AppMsg::Commit(ref t) = msg {
                            log_to_file(&format!("recv commit {}", t));
                        }
                        apply(&st, &im, msg, t0);
                    }
                }
                Err(TryRecvError::Empty) => break,
                Err(TryRecvError::Disconnected) => return Ok(()),
            }
        }
        // Keep the loop from spinning when only the socket is quiet.
        std::thread::sleep(Duration::from_millis(1));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    // done-buffering: pending state applies only on `done`, serial counts.

    #[test]
    fn done_with_no_pending_only_bumps_serial() {
        let mut st = State::default();
        st.on_done();
        assert_eq!(st.serial, 1);
        assert!(!st.active);
        assert!(st.out.is_empty());
        st.on_done();
        assert_eq!(st.serial, 2);
    }

    #[test]
    fn activate_done_shows_normal_and_emits_surrounding() {
        let mut st = State { pend_active: Some(true), pend_surrounding: Some(("ab".into(), 1, 0)), ..Default::default() };
        st.on_done();
        assert!(st.active);
        assert_eq!(st.out, vec![
            GuestMsg::Show(Purpose::Normal),
            GuestMsg::Surrounding("ab".into(), 1, 0),
        ]);
    }

    #[test]
    fn deactivate_done_hides_only_once() {
        let mut st = State { pend_active: Some(true), ..Default::default() };
        st.on_done();
        st.pend_active = Some(false);
        st.on_done();
        st.on_done(); // extra done: already hidden, no second Hide
        assert!(!st.active);
        assert_eq!(st.out, vec![GuestMsg::Show(Purpose::Normal), GuestMsg::Hide]);
    }

    #[test]
    fn purpose_change_while_active_re_shows() {
        let mut st = State { pend_active: Some(true), pend_purpose: Some(Purpose::Email), ..Default::default() };
        st.on_done();
        st.pend_purpose = Some(Purpose::Url);
        st.on_done();
        assert_eq!(
            st.out,
            vec![GuestMsg::Show(Purpose::Email), GuestMsg::Show(Purpose::Url)]
        );
    }

    #[test]
    fn deactivate_without_prior_show_emits_nothing() {
        let mut st = State { pend_active: Some(false), ..Default::default() };
        st.on_done();
        assert!(st.out.is_empty());
    }

    // purpose_of: wayland content-purpose -> bridge Purpose.

    #[test]
    fn purpose_of_maps_digits_variants() {
        let digits = [
            ContentPurpose::Digits,
            ContentPurpose::Number,
            ContentPurpose::Phone,
            ContentPurpose::Pin,
        ];
        for p in digits {
            assert_eq!(purpose_of(WEnum::Value(p)), Purpose::Digits);
        }
    }

    #[test]
    fn purpose_of_maps_named_and_unknown() {
        assert_eq!(purpose_of(WEnum::Value(ContentPurpose::Email)), Purpose::Email);
        assert_eq!(purpose_of(WEnum::Value(ContentPurpose::Url)), Purpose::Url);
        assert_eq!(purpose_of(WEnum::Value(ContentPurpose::Password)), Purpose::Password);
        // unmapped and unknown values fall back to Normal
        assert_eq!(purpose_of(WEnum::Value(ContentPurpose::Normal)), Purpose::Normal);
        assert_eq!(purpose_of(WEnum::Value(ContentPurpose::Terminal)), Purpose::Normal);
        assert_eq!(purpose_of(WEnum::Unknown(1000)), Purpose::Normal);
    }

    // surrounding text: byte offsets -> code point offsets.

    #[test]
    fn done_surrounding_bytes_to_codepoints() {
        let mut st = State { pend_active: Some(true), pend_surrounding: Some(("ğx".into(), 3, 0)), ..Default::default() };
        // 'ğ' is 2 bytes: cursor 3 = cp 2, anchor 0 = cp 0
        st.on_done();
        assert_eq!(
            st.out,
            vec![GuestMsg::Show(Purpose::Normal), GuestMsg::Surrounding("ğx".into(), 2, 0)]
        );
    }

    #[test]
    fn pending_state_cleared_after_done() {
        let mut st = State { pend_active: Some(true), pend_purpose: Some(Purpose::Digits), pend_surrounding: Some(("t".into(), 1, 1)), ..Default::default() };
        st.on_done();
        assert_eq!(st.pend_active, None);
        assert_eq!(st.pend_purpose, None);
        assert_eq!(st.pend_surrounding, None);
        // second done: serial advances, no new Show, but surrounding is kept
        // and re-emitted while active
        st.on_done();
        assert_eq!(st.serial, 2);
        assert_eq!(st.out, vec![
            GuestMsg::Show(Purpose::Digits),
            GuestMsg::Surrounding("t".into(), 1, 1),
            GuestMsg::Surrounding("t".into(), 1, 1),
        ]);
    }

    #[test]
    fn serial_wraps_at_u32_max() {
        let mut st = State::default();
        st.serial = u32::MAX;
        st.on_done();
        assert_eq!(st.serial, 0); // wrapping_add, not panic
    }

    #[test]
    fn same_purpose_does_not_re_show() {
        let mut st = State { pend_active: Some(true), pend_purpose: Some(Purpose::Email), ..Default::default() };
        st.on_done();
        st.on_done(); // no pending change: no second Show
        assert_eq!(st.out, vec![GuestMsg::Show(Purpose::Email)]);
    }

    #[test]
    fn deactivate_reactivation_shows_again() {
        let mut st = State::default();
        st.pend_active = Some(true);
        st.on_done();
        st.pend_active = Some(false);
        st.on_done();
        st.pend_active = Some(true);
        st.on_done();
        assert_eq!(st.out, vec![
            GuestMsg::Show(Purpose::Normal),
            GuestMsg::Hide,
            GuestMsg::Show(Purpose::Normal),
        ]);
    }
}
