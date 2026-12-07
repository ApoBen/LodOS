# GNOME 49+ headless proot spike (T402)

SEARCHED= `gh search repos 'gnome-shell proot' --sort updated --limit 20` returned no repositories; `gh search repos 'gnome without systemd' --sort updated --limit 20` returned dantrell/gentoo-project-gnome-without-systemd, verified with `gh api repos/dantrell/gentoo-project-gnome-without-systemd` (public; no license metadata). Existing shim evidence: `docs/research/systemd1-shim-build.md`, `docs/research/systemd1-shim-consumers.md`, `docs/research/systemd1-shim-phone.md`.
GNOME_VERSION=51.0 (Debian sid, gnome-shell 51.0-4+b1; mutter 51.0)
STARTED=yes
SHELL_STDERR=`Running GNOME Shell (using mutter 51.0) as a Wayland display server`; `Created surfaceless renderer without GPU`; `Added virtual monitor Meta-0`; `GNOME Shell started`; `Failed to start state machine: can't access property "connectObject", this._loginUser is null`; `Failed to start animation: Gly.LoaderError ... bwrap ... exited ... status 159`; missing optional PolicyKit1/UPower/GeoClue2/evolution services. Shell stayed running until the 45 s capture timeout. The corrected Screenshot D-Bus method returned `org.freedesktop.DBus.Error.AccessDenied: Screenshot is not allowed`; the saved PNG is a diagnostic card, not a framebuffer capture.
BLOCKERS=GNOME Shell login manager needs `org.freedesktop.login1` on the system bus: without elogind, activation failed and Shell exited; with private dbus-daemon plus elogind, Shell started but its session state machine saw `_loginUser is null`. The session-bus systemd1 shim was installed but standalone gnome-shell made no `org.freedesktop.systemd1` calls, so shim behavior was not exercised by GNOME. No failed shim calls were observed.
VERDICT=shim-gaps GNOME 51 headless starts with elogind, but this run neither exercised the systemd1 shim nor established a complete usable session.
NEXT=Install gnome-session and launch a full GNOME session with session-bus monitoring to capture actual systemd1 calls; diagnose the elogind `_loginUser` state and use Mutter screencast or an authorized screenshot path.


## T404 full session
SESSION_STARTED=yes (GNOME Shell 51 reached “GNOME Shell started” on its virtual monitor; gnome-session started its target but did not launch the compositor itself)
LOGIN_USER_OK=no (the uid-1000 PAM session ended before Shell launch; Shell ran as uid 0 and elogind supplied no usable login user)
SYSTEMD1_CALLS=6 UnsetAndSetEnvironment, GetUnit, ResetFailed, StartUnit
SHIM_FAILS=none (shim owned the name and reached gnome-session@gnome.target; gnome-session separately reported graphical-session.target not loaded)
SCREENSHOT=none (unsafe-mode Screenshot returned success but left an empty file; screenshot and screencast paths did not yield a frame, so no real PNG is claimed)
NEXT2=run compositor and session inside persistent uid-1000 elogind PAM session; investigate Mutter headless framebuffer readback and capture a verified frame before claiming screenshot success
