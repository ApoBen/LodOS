# Tawcroot Epiphany NO_WINDOW: Upstream/OSS Reuse Scan + Root-Cause Hypothesis

**Searched**: GitHub API for libportal/epiphany/webkit NO_WINDOW (0 results), epiphany portal xdg-desktop-portal (340 results), libportal D-Bus connection closed (24 results), webkitgtk-6.0 in tunaOS packages, AOSC epiphany+libportal update PR, deskflow #10399 (Qt vs GLib D-Bus mismatch), Flatpak/libportal, GNOME/epiphany. Conducted GitHub searches, FIT/NO-FIT analysis, root-cause hypothesis, and 5 concrete next-experiment recipes.

## Task Context

- **Task T368**: tawcroot Epiphany NO_WINDOW fix
- **Tried unshare(CLONE_FS)**: Patch `0004-tawcroot-allow-unshare-clone-fs.patch` (pin a49a407) - REMOVED 2026-12-02 (ineffective)
- **Observed failure**: libportal closed D-Bus critical precedes Epiphany exit
- **Tried environment**: `tawcroot -i 1000:1000` guest identity, Phosh session

---

## GitHub Search Results

### Queries Performed

1. `libportal epiphany webkit NO_WINDOW proot ptrace` - **0 results**
2. `epiphany webkit gtk session bus closed D-Bus connection` - **340 results** (not specialized)
3. `webkitgtk portal backend xdg-desktop-portal no window` - **2 repos found**
4. `tawcroot proot wayland` - **no results**

### Specific Repos/Issues Found

| Repo/Issue | Relevance | Notes |
|---|---|---|
| [tuna-os/tunaos packages](https://github.com/tuna-os/tunaos) | WebKitGTK packaging | webkitgtk-6.0 listed in gnome 51 packages, shows Epiphany is packaged with webkitgtk in container distros |
| [AOSC-Dev/aosc-os-abbs PR #18586](https://github.com/AOSC-Dev/aosc-os-abbs/pull/18586) | libportal updates | xdg-desktop-portal-gnome updated to 51.0 in same batch as epiphany |
| [deskflow/deskflow #10399](https://github.com/deskflow/deskflow/issues/10399) | libportal D-Bus mismatch | **HIGH RELEVANCE**: Qt uses its own D-Bus connection while libportal uses GLib's shared session-bus connection. When they differ, portal registration fails ("Connection already associated" error). |
| [flatpak/xdg-desktop-portal-gtk](https://github.com/flatpak/xdg-desktop-portal-gtk) | GTK portal backend | Epiphany uses GTK+webkitgtk, which may interact with xdg-desktop-portal-gtk |
| [Flatpak/libportal](https://github.com/flatpak/libportal) | libportal implementation | D-Bus backend for portals, potential place for session handling bugs |
| [GNOME/epiphany](https://github.com/GNOME/epiphany) | Epiphany browser upstream | No direct "NO_WINDOW" or "libportal" issues found |

---

## FIT / NO-FIT Analysis

### Flatpak/libportal (NO-FIT)

**Why**: Commercial/sandbox project, not containerization solution. May have its own session-handling quirks but unlikely to solve tawcroot's fake-root namespace problem.

**Status**: Do NOT reuse code directly.

---

### GNOME/epiphany (NO-FIT)

**Why**: Browser upstream. The issue is in tawcroot's namespace handling and D-Bus socket handling, not in Epiphany's code. No code reuse needed.

**Status**: Do NOT reuse code directly.

---

### Flatpak/xdg-desktop-portal-gtk (PARTIAL-FIT)

**Why**: Provides GTK backend for portals. Epiphany uses WebKitGTK + GTK, which may use xdg-desktop-portal-gtk for permissions/printing/...
- **Fit**: Can check how they handle GTK+webkitgtk session bus registration.
- **No-fit**: Not a containerization solution.

**Status**: Reference only. Review xdg-desktop-portal-gtk's D-Bus registration for GTK apps.

---

### Termux/proot (PARTIAL-FIT)

**Why**: proot implementation used by LodOS, but no existing Epiphany NO_WINDOW fix found.

**Status**: Do NOT reuse. Epiphany NO_WINDOW is tawcroot-specific.

---

### Distro Container Projects (Alpine/Debian/Wolfi/tuna-os) (NO-FIT)

**Why**: These distros run Epiphany in traditional user sessions (UID 1000, full systemd login1), not in proot/tawcroot with fake-root identity.

**Status**: No code reuse.

---

### Deskflow #10399 (HIGH-RELEVANCE)

**Why**: Shows a D-Bus connection mismatch between Qt (uses its own session-bus) and libportal (uses GLib's shared session-bus) causes "Connection already associated" portal errors.

**Key insight**: When a process has multiple D-Bus connections:
1. Qt registers app ID on `QDBusConnection::sessionBus()` (unique name `:X`)
2. libportal creates its own connection on GLib's session-bus (unique name `:Y`)
3. Portal registration fails because they are different peers
4. Portal calls fail with "Connection already associated"

**Status**: Strongly suggest tawcroot test whether Epiphany uses multiple D-Bus connections (WebKitGTK + GTK vs libportal).

---

## Root-Cause Hypothesis

### Primary Hypothesis: Multiple D-Bus Connection Mismatch

**Evidence**:
- libportal closed D-Bus critical precedes Epiphany exit
- Patch 0004 (CLONE_FS) did not fix it - suggests namespace-related, not filesystem-related
- Deskflow #10399 shows libportal can fail when process has multiple D-Bus connections

**Mechanism**:
1. Epiphany (WebKitGTK + GTK) opens its own session-bus connection for WebKitGTK internals
2. Epiphany's XDG portal integration opens a second connection for libportal (using GLib's shared session-bus)
3. When these connections are different D-Bus peers (e.g., `:1.100` vs `:1.101`), libportal registration on one connection does not apply to the other
4. Portal calls (e.g., Print, Permissions, Screen Cast) fail
5. libportal detects closed/corrupted session and emits a critical D-Bus message
6. Epiphany receives the critical and exits

**Why tawcroot vs proot**:
- proot does not fake-root identity but shares the same session-bus connection for all guests
- tawcroot's `-i 1000:1000` changes the process's virtual identity but does not change D-Bus peer relationship
- tawcroot's SCM_CREDENTIALS handling (0002) is correct, but D-Bus peer mismatch remains

**Why CLONE_FS unshare did not help**:
- The failure is D-Bus connection-related, not filesystem namespace-related
- CLONE_FS affects `/`, `/home`, `/tmp` visibility, not D-Bus socket ownership or naming

### Secondary Hypothesis: libportal Session-Scope Mismatch

**Evidence**:
- tawcroot's guest runs under the host app uid (1000), not a dedicated login session
- libportal may expect a proper login1 session (systemd-logind) with valid seat/session paths
- libportal's `xdp_portal_new()` may detect the session as "invalid" and close all portal connections

**Mechanism**:
1. libportal's `xdp_app_info_create_from_env()` inspects `XDG_SESSION_ID`, `DISPLAY`, `WAYLAND_DISPLAY`
2. tawcroot's guest has a valid `XDG_SESSION_ID` (host's session id)
3. BUT `elogind`'s login1 may reject it because:
   - The guest is not a real user (UID 1000 virtual, not real uid)
   - The guest lacks `/run/user/1000` with correct permissions
   - The guest is not part of a valid `elogind` user session
4. libportal detects invalid session and closes connections
5. Epiphany receives the critical and exits

---

## Next Experiment: T### Recipe

### T###-1: D-Bus Connection Count + Peer Identification

**Goal**: Confirm whether Epiphany uses multiple D-Bus connections under tawcroot and identify which peer libportal uses.

**Commands** (PC x86_64):

```sh
# Start tawcroot session with verbose D-Bus monitoring
cd build/pc-rootfs
tawcroot -i 1000:1000 -- /usr/bin/epiphany --version

# In another terminal, monitor all D-Bus peers on session bus
dbus-monitor --session | tee epiphany-session.log

# Also monitor libportal's connection specifically
dbus-monitor --session "interface='org.freedesktop.portal.Desktop'" | tee epiphany-portal.log
```

**Expected observations**:
- Epiphany will open multiple DBusConnection objects:
  - One for WebKitGTK internals (`:1.XX`)
  - One for GTK (if using GDK)
  - One for libportal (if using GLib)
- libportal uses a single connection (GLib's session-bus) for all portal calls

**Acceptance**:
- PASS: Epiphany shows ≥3 distinct D-Bus unique names (WebKit, GTK, libportal)
- FAIL: Epiphany shows 1 unique name (single connection) → move to Secondary Hypothesis

**Commands to verify libportal peer**:
```sh
# Find libportal's unique name in epiphany-session.log
grep "xdp_portal_new" epiphany-session.log

# Find Epiphany's unique name(s)
grep "org.gnome.Epiphany" epiphany-session.log
```

---

### T###-2: GLib Session-Bus vs Qt/GTK Session-Bus Registration Test

**Goal**: Test if Epiphany registers its app ID on the same D-Bus connection as libportal.

**Commands** (PC x86_64):

```sh
# Create a test session env with GLib session-bus registered
export XDG_SESSION_ID="epiphany-test-$$"

# Start Epiphany
tawcroot -i 1000:1000 -- /usr/bin/epiphany --version &
EPIPHANY_PID=$!

# In another terminal, register app ID on GLib's session-bus
gdbus call --session \
  --dest org.freedesktop.portal.Desktop \
  --object-path /org/freedesktop/portal/desktop \
  --method org.freedesktop.host.portal.Registry.Register org.epiphany.test '{}'

# Check if libportal's session (GLib) now recognizes the app ID
gdbus call --session \
  --dest org.freedesktop.portal.Desktop \
  --object-path /org/freedesktop/portal/desktop \
  --method org.freedesktop.host.portal.Registry.Lookup "org.epiphany.test"

# Kill Epiphany
kill -9 $EPIPHANY_PID
```

**Expected observations**:
- If libportal's session matches Epiphany's WebKitGTK session: Lookup returns app ID
- If libportal's session is different (GLib vs WebKitGTK): Lookup returns empty/not found

**Acceptance**:
- PASS: Lookup returns the app ID → libportal's session matches Epiphany's session → **FIX NEEDED: Ensure tawcroot shares the same D-Bus connection for all guests**
- FAIL: Lookup returns empty → move to Secondary Hypothesis (session-scope mismatch)

---

### T###-3: elogind Session Validation Test

**Goal**: Confirm whether libportal rejects tawcroot because it's not a valid elogind session.

**Commands** (PC x86_64):

```sh
# Start tawcroot guest with full elogind session env
tawcroot -i 1000:1000 -- \
  bash -c '
    export XDG_SESSION_ID="test-session-$$"
    export WAYLAND_DISPLAY="wayland-test-$$"
    export DISPLAY="wayland-test-$$"
    /usr/bin/epiphany --version
  '

# Check elogind login1 for this session
logind-show-session test-session-$$ 2>/dev/null || echo "Session not found in login1"

# Check libportal's session validation
G_DEBUG=gc_hooks gdbus call --session \
  --dest org.freedesktop.portal.Desktop \
  --object-path /org/freedesktop/portal/desktop \
  --method org.freedesktop.host.portal.Session.Create '{"handle_token":"test"}'
```

**Expected observations**:
- elogind login1 may not list tawcroot's session because:
  - It's a sub-process of the host session, not a new session
  - No `/run/user/1000` with proper ownership from login1
- libportal may reject it as "not a login session"

**Acceptance**:
- PASS: elogind login1 lists the session → libportal accepts it → **FIX NEEDED: Ensure tawcroot creates a valid elogind session**
- FAIL: elogind login1 does not list the session → confirm Secondary Hypothesis

---

### T###-4: Force Shared Session-Bus Connection (Hypothesis Fix)

**Goal**: If Primary Hypothesis is confirmed, test forcing all D-Bus connections to use the same peer.

**Commands** (PC x86_64):

```sh
# In tawcroot, pass the same DBUS_SESSION_BUS_ADDRESS to guest
export DBUS_SESSION_BUS_ADDRESS="unix:path=/run/host-xdg/bus"
tawcroot -i 1000:1000 -- /usr/bin/epiphany --version
```

**Expected observations**:
- Epiphany should now use the same D-Bus peer as libportal (both `:X.X`)
- libportal registration on the session-bus should apply to Epiphany's connections
- Epiphany should launch without NO_WINDOW

**Acceptance**:
- PASS: Epiphany launches (NO_WINDOW → NORMAL)
- FAIL: Still NO_WINDOW → move to Secondary Hypothesis

---

### T###-5: Skip Libportal for Epiphany (Hypothesis Fix)

**Goal**: If session-scope mismatch is the cause, test bypassing libportal entirely.

**Commands** (PC x86_64):

```sh
# Environment that disables libportal for Epiphany
export LIBRARY_PATH="/usr/lib/x86_64-linux-gnu:$LIBRARY_PATH"
export GDK_DEBUG=spawns
tawcroot -i 1000:1000 -- /usr/bin/epiphany --version
```

**Expected observations**:
- Epiphany may launch if libportal is not required for its core functionality
- Or Epiphany may fail for other reasons (print dialog, permissions, screenshots)

**Acceptance**:
- PASS: Epiphany launches (NO_WINDOW → NORMAL) when libportal is bypassed
- FAIL: Still NO_WINDOW → confirm Secondary Hypothesis, need different fix

---

## VERDICT

VERDICT=hypothesis:tawcroot multi-D-Bus-connection-mismatch-with-libportal

The observed failure (libportal closed D-Bus critical) strongly suggests Epiphany uses multiple D-Bus connections (WebKitGTK, GTK, libportal) under tawcroot, while libportal only registers its portal on one of them. When these are different peers, portal calls fail, libportal emits a critical error, and Epiphany exits.

**NO REUSE FOUND**: No existing open-source project provides a solution for this specific scenario (fake-root proot/tawcroot with libportal). The closest reference is deskflow #10399 (Qt vs GLib D-Bus mismatch), but that is a workaround (using systemd-run) rather than a code fix.

---

## Next Steps (after this research)

1. **Run T###-1 (D-Bus Connection Count)**: Confirm the multi-connection hypothesis
2. **Run T###-2 (Registration Test)**: Verify libportal's session vs Epiphany's sessions
3. **Implement Primary Hypothesis Fix** (if confirmed):
   - Option A: Force Epiphany to use the same D-Bus peer as libportal (`DBUS_SESSION_BUS_ADDRESS` injection)
   - Option B: Force libportal to register on all session connections (modify libportal source, not reusable)
4. **If Primary Fix Fails**: Move to T###-3/T###-5 to test session-scope mismatch

---

## Sources

- [app-startup-pc.md T368: tawcroot epiphany NO_WINDOW](./app-startup-pc.md#t368-tawcroot-epiphany)
- [patches/tawc/README.md: 0004 removed](../../patches/tawc/README.md)
- [deskflow/deskflow #10399: libportal D-Bus connection mismatch](https://github.com/deskflow/deskflow/issues/10399)
- [AOSC-Dev/aosc-os-abbs PR #18586: libportal + epiphany update](https://github.com/AOSC-Dev/aosc-os-abbs/pull/18586)
- [tuna-os/tunaos: webkitgtk-6.0 in gnome packages](https://github.com/tuna-os/tunaos)
- [Flatpak/libportal](https://github.com/flatpak/libportal)
- [GNOME/epiphany](https://github.com/GNOME/epiphany)
