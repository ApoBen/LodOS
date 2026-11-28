//! zwp_input_method_v2 binding (feature `wl`).
//!
//! App messages are applied to the compositor's input method; input method
//! events are translated to guest messages for the app. Compositor state
//! (activate/deactivate, content type, surrounding text) is buffered until the
//! `done` event, as the protocol requires.

use crate::client::Client;
use crate::proto::{AppMsg, GuestMsg, Purpose};
use crate::text::{cp_to_byte, span_to_bytes, byte_to_cp};
use std::error::Error;
use std::sync::mpsc::{Receiver, TryRecvError};
use std::time::Duration;

use wayland_client::{
    globals::{registry_queue_init, GlobalListContents},
    protocol::{wl_registry, wl_seat::WlSeat},
    Connection, Dispatch, EventQueue, Proxy, QueueHandle, WEnum,
};
use wayland_protocols::wp::text_input::zv3::client::zwp_text_input_v3::ContentPurpose;
use wayland_protocols_misc::zwp_input_method_v2::client::{
    zwp_input_method_manager_v2::ZwpInputMethodManagerV2,
    zwp_input_method_v2::{self, ZwpInputMethodV2},
};

const POLL_MS: i32 = 50;

#[derive(Default)]
struct State {
    im: Option<ZwpInputMethodV2>,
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
    fn event(_: &mut Self, _: &WlSeat, _: <WlSeat as Proxy>::Event, _: &(), _: &Connection, _: &QueueHandle<Self>) {}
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
            Event::Activate => state.pend_active = Some(true),
            Event::Deactivate => state.pend_active = Some(false),
            Event::ContentType { purpose, .. } => state.pend_purpose = Some(purpose_of(purpose)),
            Event::SurroundingText { text, cursor, anchor } => {
                state.pend_surrounding = Some((text, cursor, anchor))
            }
            Event::Done => state.on_done(),
            Event::Unavailable => {
                eprintln!("lodos-ime: input method unavailable (another IME is active?)");
            }
            _ => {}
        }
    }
}

/// Apply one app message to the input method. Commit/preedit/delete all end
/// with `commit(serial)`, which is what makes the compositor apply them.
fn apply(st: &State, im: &ZwpInputMethodV2, msg: AppMsg) {
    match msg {
        AppMsg::Hello(_) => {}
        AppMsg::Commit(t) => {
            im.commit_string(t);
            im.commit(st.serial);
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
        // TODO(T153-live): needs zwp_virtual_keyboard_v1 plus an uploaded keymap.
        AppMsg::Key(k) => eprintln!("lodos-ime: key {k:?} not implemented yet; dropped"),
    }
}

/// Run the Wayland event loop and the socket message pump until the app
/// socket closes or an error occurs.
pub fn run(client: &Client, rx: Receiver<AppMsg>) -> Result<(), Box<dyn Error>> {
    use std::os::fd::{AsFd, AsRawFd};

    let conn = Connection::connect_to_env()?;
    let (globals, mut queue): (_, EventQueue<State>) = registry_queue_init(&conn)?;
    let qh = queue.handle();
    let mut st = State::default();

    let seat: WlSeat = globals.bind(&qh, 1..=9, ())?;
    let mgr: ZwpInputMethodManagerV2 = globals.bind(&qh, 1..=1, ())?;
    st.im = Some(mgr.get_input_method(&seat, &qh, ()));
    queue.roundtrip(&mut st)?;

    let fd = conn.as_fd().as_raw_fd();
    loop {
        queue.dispatch_pending(&mut st)?;
        for m in st.out.drain(..) {
            client.send(&m)?;
        }
        conn.flush()?;

        if let Some(guard) = queue.prepare_read() {
            let mut pfd = libc::pollfd { fd, events: libc::POLLIN, revents: 0 };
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
                        apply(&st, &im, msg);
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
