# PC Core App Startup Matrix & Profiling (T321)

## Environment & Method

- **Guest:** `build/pc-rootfs` (Debian 13 Trixie amd64, `libgtk-4-1 4.18.6+ds-2`, `libadwaita-1-0 1.7.6`, `libgl1-mesa-dri 25.0.7`, `libvulkan1 1.4.309` with no Vulkan ICD).
- **Session:** `scripts/pc-app-matrix.sh` reuses `scripts/pc-phosh-session.sh` inside `scripts/pc-guest.sh` (`proot -0 --link2symlink --sysvipc --kill-on-exit`), running `dbus-daemon` (system) + `elogind` + `dbus-run-session` + `phoc` (`WLR_BACKENDS=wayland WLR_RENDERER=pixman`, 720x1600 nested on headless `lodos-wl`) + `/usr/libexec/phosh`.
- **Timing:** 3 runs per installed app inside the same `proot` session. Run 1 = **cold** (fresh per-app `XDG_CACHE_HOME` directory); Runs 2–3 = **warm** (reusing that cache, median reported). Time measured from `exec` to first mapped `xdg_toplevel` (`WAYLAND_DEBUG=client`: `xdg_surface.ack_configure` + `wl_surface.attach(wl_buffer)` + `wl_surface.commit`, cross-checked with `wlrctl toplevel list`).
- **`strace -f -c`:** run inside an isolated throwaway copy (`scripts/spike-sandbox.sh --make t321`, `bwrap`, `strace 6.13`) because `proot` occupies `ptrace`. `bwrap` vs `proot` timing was measured on the identical `build/pc-rootfs` to isolate `proot` overhead.

---

## App Matrix

| App | Binary | Status | Cold (Run 1) | Warm (Runs 2–3) | `wl_conn` / `xdg_tl` (Cold) | First stderr line | Package list status |
|---|---|---|---:|---:|---:|---|---|
| `nautilus` | — | `MISSING` | — | — | — | — | In Android `ProbeActivity.kt` (`installDesktopApps`); **missing** from `scripts/pc-guest.sh` |
| `gnome-text-editor` | `/usr/bin/gnome-text-editor` (`48.3-3`) | `OK` | **913 ms** | **277 ms** (278, 277) | 34 / 214 ms | `Gtk-WARNING: Unable to acquire the address of the accessibility bus: ServiceUnknown (org.a11y.Bus)...` | In `scripts/pc-guest.sh` & `ProbeActivity.kt` |
| `gnome-console` | — (`kgx` / `gnome-console`) | `MISSING` | — | — | — | — | In Android `ProbeActivity.kt`; **missing** from `scripts/pc-guest.sh` (PC only has `foot`) |
| `gnome-control-center` | `/usr/bin/gnome-control-center` (`48.4-1`) | `OK` | **1032 ms** | **574 ms** (593, 555) | 170 / 553 ms | `Gtk: WARNING: Unable to acquire the address of the accessibility bus: ServiceUnknown (org.a11y.Bus)...` | Transitive dep of `phosh` (not explicit in `scripts/pc-guest.sh`) |
| `gnome-calculator` | `/usr/bin/gnome-calculator` (`48.1-2`) | `OK` | **1051 ms** | **249 ms** (249, 250) | 35 / 220 ms | `Gtk-WARNING: Unable to acquire the address of the accessibility bus: ServiceUnknown (org.a11y.Bus)...` | In `scripts/pc-guest.sh` & `ProbeActivity.kt` |
| `loupe` | — (`loupe` / `eog`) | `MISSING` | — | — | — | — | **Missing everywhere** (neither `scripts/*` nor `ProbeActivity.kt`) |
| `epiphany` | — (`epiphany` / `firefox-esr`) | `MISSING` | — | — | — | — | `epiphany-browser` in `ProbeActivity.kt` only; `firefox-esr` listed in `GuestSessionService.kt` favorites but not installed anywhere; **missing** from `scripts/pc-guest.sh` |
| *`foot` (non-GTK ref)* | `/usr/bin/foot` (`1.21.0-2`) | `OK` | **29 ms** | **29 ms** (31, 28) | 12 / 17 ms | `warn: wayland.c:1729: compositor does not implement server-side cursors...` | In `scripts/pc-guest.sh` |

All 3 installed core GTK4/libadwaita apps map cleanly (`STATUS=OK`, 0 crashes, 0 hangs). `gnome-control-center` is the slowest overall (**1032 ms cold / 574 ms warm**); `gnome-calculator` has the worst cold spike (**1051 ms cold / 249 ms warm**, 4.2x cold/warm ratio).

---

## Causes

Ranked by measured millisecond impact on startup (cold / warm):

| Rank | Cause | Measured Impact (PC) | Scope: PC vs Phone |
|---:|---|---:|---|
| 1 | **GTK 4.18 double EGL `llvmpipe` init + `GskGLRenderer` LLVM JIT shader compilation & `mesa_shader_cache_db` (52 subdirs, 2.0 MB)** | **+440 to +996 ms cold**, **+88 to +162 ms warm** | **Both** (exact same bug whenever phone falls back to `llvmpipe`; even with PanVK/Zink, `mesa_shader_cache_db` still hits proot `openat`/`fstat` + ARM64 shader compile) |
| 2 | **`proot` ptrace interception (`-0` + `--link2symlink` double stops on `openat`/`fstat`/`newfstatat`/`getdents64`)** | **+216 to +257 ms** on `gnome-control-center` (`418 vs 202 ms` cairo, `870 vs 613 ms` default); **+19 to +260 ms** on TextEditor/Calculator | **Both — much worse on phone** (`fs` parity drops from `0.17` on PC to `0.03` on POCO X7 Pro -> projected **~1.2–2.0 s** on phone per heavy GTK4 app) |
| 3 | **`gnome-control-center` shared-library graph & panel/icon/locale probing (254 `.so` libs, 73,291 relocations)** | **~200 ms** baseline (`bwrap` + `cairo`), +150 ms on first cold page-cache miss | **Both** (ARM64 slower single-core relocation + NAND read on cold boot) |
| 4 | **Missing session/system D-Bus services (`org.a11y.Bus`, `org.freedesktop.portal.Desktop`, `SessionManager`, `NetworkManager`, `ModemManager1`)** | **~10–35 ms** on PC (`0.03 ms` fast-fail per call; **0** `NoReply` 25 s waits) | **PC benign / Phone risk**: on PC `at-spi2-core`/`xdg-desktop-portal`/`gvfs` are absent so calls fail fast; on phone if `.service` files are installed (e.g., `gvfs`/`at-spi2-core`/tracker pulled by `nautilus`), broken activation can trigger **25 s `NoReply`** or spawn extra daemons |
| 5 | **Fontconfig cache check (`/var/cache/fontconfig/*.cache-9`)** | **~0 ms rebuild** (171 config/font path syscalls, cache hits cleanly; forced rebuild = +12 ms in `bwrap`) | **Both** (low on minimal PC fonts; risky on phone if `fc-cache -f` is not pre-run after installing Noto/CJK/emoji fonts under proot) |
| 6 | **GSettings `dconf` activation vs `memory` backend** | **+7 ms cold / 0 ms warm** (`192 vs 185 ms` in `bwrap` cairo; `ca.desrt.dconf` activates cleanly) | **Both** (minor on PC; small extra `proot` spawn on phone first launch) |

### Cause 1 Detail: GTK 4.18 + Mesa `llvmpipe` Double-Init & Shader Cache Storm

`GDK_DEBUG=opengl,vulkan GSK_DEBUG=renderer` on `gnome-calculator` and `gnome-control-center` revealed a GTK 4.18 fallback bug on software-rendered Wayland sessions:
1. GTK4 probes Vulkan (`libvulkan1`, no ICDs -> fails).
2. GTK4 probes GL -> loads `libEGL_mesa`, `libgallium`, `libLLVM`, creates an EGL 3.0 ES context on `llvmpipe`, prints `Not using GL: renderer is llvmpipe`, and rejects it on pass 1.
3. GTK4's renderer fallback then creates a **second** EGL 3.0 ES context on `llvmpipe` and still selects `GskGLRenderer` (`Using renderer 'GskGLRenderer' for surface 'GdkWaylandToplevel'`), compiling GLSL ES 3.20 shaders via LLVM JIT across ~26 worker threads and writing **2.0 MB across 52 subdirectories** in `$XDG_CACHE_HOME/mesa_shader_cache_db`.

Setting `GSK_RENDERER=cairo` skips EGL, `libLLVM`, `llvmpipe`, and `mesa_shader_cache_db` completely:
- `gnome-calculator`: **1158 ms -> 162 ms cold (-996 ms, 7.1x faster)**; **262 ms -> 154 ms warm (-108 ms)**
- `gnome-text-editor`: **921 ms -> 178 ms cold (-743 ms, 5.2x faster)**; **319 ms -> 188 ms warm (-131 ms)**
- `gnome-control-center`: **1032 ms -> 435 ms cold (-597 ms, 2.4x faster)**; **574 ms -> 412 ms warm (-162 ms)**

### Cause 2 Detail: `strace -f -c` & `proot` vs `bwrap`

Inside `spike-sandbox` (`bwrap`), `strace -f -c` on `gnome-control-center` (default cold vs `GSK_RENDERER=cairo` warm) and `gnome-text-editor` (default cold):

| Metric | `gnome-control-center` (default cold) | `gnome-control-center` (`cairo` warm) | `gnome-text-editor` (default cold) |
|---|---:|---:|---:|
| Total syscalls | **37,655** | **7,453** (-5.1x) | **45,989** |
| Threads (`clone3`) | 43 | 17 (-2.5x) | 46 |
| `futex` wait time | 2.34 s (4,496 calls) | 0.11 s (1,325 calls) | 4.60 s (2,668 calls) |
| `openat` (proot-trapped) | **2,777** (2,096 in `mesa_shader_cache_db`) | **635** (-4.4x) | **3,012** |
| `fstat` (proot `-0`/`--link2symlink` trapped) | **3,630** | **438** (-8.3x) | **4,104** |
| `flock` / `lseek` / `fcntl` | 4,164 / 5,319 / 2,090 | 0 / 1 / 7 | 5,000 / 6,360 / 2,508 |
| `brk` / `mkdir` / `unlink` | 647 / 52 / 100 | 58 / 0 / 0 | 780 / 53 / 100 |
| `newfstatat` / `access` / `readlink` | 302 / 333 / 81 | 268 / 333 / 81 | 329 / 231 / 81 |

Path hotspots for `gnome-control-center` (`cairo` mode, 904 path calls): `/usr/lib/x86_64-linux-gnu` (136, 47 ENOENT), `/usr/share/fontconfig` (90), `/usr/share/icons` (77), `/usr/bin/gnome-control-center` (54), `/usr/lib/locale` (52, 26 ENOENT), `/usr/local/share` (40, 37 ENOENT), `/usr/share/X11` (37), `/usr/share/applications` (34), `/root/.local/share` (30, 28 ENOENT), `/etc/fonts/conf.avail` (24), `/usr/share/fonts` (24).

Direct `proot` vs `bwrap` timing on the same `build/pc-rootfs`:

| App | Mode | `bwrap` Cold / Warm | `proot` Cold / Warm | `proot` Delta (Cold / Warm) |
|---|---|---:|---:|---:|
| `gnome-control-center` | default (`llvmpipe` GL) | 613 / 305 ms | 870 / 507 ms | **+257 / +202 ms** |
| `gnome-control-center` | `GSK_RENDERER=cairo` | 201 / 202 ms | 424 / 418 ms | **+223 / +216 ms** |
| `gnome-text-editor` | default (`llvmpipe` GL) | 853 / 260 ms | 921 / 319 ms | **+68 / +59 ms** |
| `gnome-text-editor` | `GSK_RENDERER=cairo` | 159 / 174 ms | 178 / 188 ms | **+19 / +14 ms** |
| `gnome-calculator` | default (`llvmpipe` GL) | 898 / 214 ms | 1158 / 262 ms | **+260 / +48 ms** |
| `gnome-calculator` | `GSK_RENDERER=cairo` | 124 / 126 ms | 162 / 154 ms | **+38 / +28 ms** |
| `foot` | default | 19 / 15 ms | 29 / 29 ms | +10 / +14 ms |

### Cause 3 Detail: Dynamic Linker Graph

`ldd` count and `LD_DEBUG=statistics`:
- `gnome-control-center`: **254 shared libs**, 73,291 symbol + 164,635 relative relocations (23.2M cycles; `wl_conn` takes 91–170 ms alone).
- `gnome-text-editor`: **112 shared libs**, 30,623 symbol + 103,146 relative relocations (6.5M cycles; `wl_conn` 25–34 ms).
- `gnome-calculator`: **111 shared libs**, 32,462 symbol + 100,090 relative relocations (5.7M cycles; `wl_conn` 26–35 ms).
- `foot`: **24 shared libs** (`wl_conn` 5–12 ms).

### Cause 4 Detail: `dbus-monitor` & A/B Environment Matrix

Session + system `dbus-monitor` during `gnome-control-center` launch:
- **0** `NoReply` / 25 s waits; **max reply latency = 0.03 ms**.
- Fast-failing missing services on session bus: `org.freedesktop.portal.Desktop` (`Register`, `Properties.Get`, `StartServiceByName`, 4x `Settings.Read`), `org.a11y.Bus` (`GetAddress` -> `Gtk-WARNING` on every GTK4 app), `org.gnome.SessionManager`, `org.xfce.SessionManager`.
- Fast-failing missing services on system bus: `org.freedesktop.NetworkManager`, `org.freedesktop.ModemManager1`.
- Note from `phosh.log`: system-bus `org.freedesktop.UPower` fails immediately because `dbus-daemon-launch-helper` cannot run setuid under `proot`.

Full A/B table (`proot` session, fresh per-app `XDG_CACHE_HOME` for cold Run 1, median of Runs 2–3 for warm):

| Variant | `gnome-control-center` (Cold / Warm) | `gnome-text-editor` (Cold / Warm) | `gnome-calculator` (Cold / Warm) | Notes |
|---|---:|---:|---:|---|
| Baseline (default) | 1035 / 551 ms | 883 / 256 ms | 957 / 242 ms | `GskGLRenderer` on `llvmpipe` |
| `GSK_RENDERER=cairo` | **461 / 439 ms** | **154 / 152 ms** | **136 / 139 ms** | **-574 / -729 / -821 ms cold** (2.2–7.0x) |
| `GSK_RENDERER=ngl` | 861 / 512 ms | 862 / 258 ms | 977 / 256 ms | Same `llvmpipe` shader path as default |
| `GSK_RENDERER=vulkan` | 867 / 532 ms | 970 / 293 ms | 952 / 256 ms | No Vulkan ICD -> falls back to `GskGLRenderer` |
| `NO_AT_BRIDGE=1` | 896 / 526 ms | 954 / 254 ms | 989 / 248 ms | GTK3 env; GTK4 still warns `org.a11y.Bus` |
| `GTK_A11Y=none` | 891 / 517 ms | 877 / 245 ms | 959 / 240 ms | Silences GTK4 `org.a11y.Bus` warning + skips a11y init |
| `GIO_USE_VFS=local` | 980 / 553 ms | 874 / 253 ms | 972 / 245 ms | Neutral on PC (`gvfs` not installed); **critical on phone** where `nautilus` pulls `gvfs` |
| Tracker off (`*_SPARQL_BACKEND=dummy`) | 875 / 528 ms | 897 / 262 ms | 991 / 259 ms | Neutral on PC (`tinysparql`/`localsearch` not installed); **critical on phone** with `nautilus` |
| Combined (`cairo` + `GTK_A11Y=none` + `NO_AT_BRIDGE=1` + `GIO_USE_VFS=local`) | **410 / 394 ms** | **168 / 161 ms** | **145 / 133 ms** | Best overall (-625 ms cold / -157 ms warm on `gcc`) |

## Applied (T329)

The PC Phosh session now exports `GSK_RENDERER=${LODOS_GSK_RENDERER:-cairo}`, `GTK_A11Y=none`, `NO_AT_BRIDGE=1`, and `GIO_USE_VFS=local` before starting the session client. The generated guest session environment applies the same values to the session bus and desktop services, so D-Bus-activated clients inherit them. Matrix results below use three runs per app; warm is the median of runs 2–3. Baseline values are from the original T321 default-renderer matrix above.

| App | Before Cold / Warm (ms) | After Cold / Warm (ms) | Status |
|---|---:|---:|---|
| `nautilus` | — / — | — / — | MISSING |
| `gnome-text-editor` | 913 / 277 | 155 / 155 | OK |
| `gnome-console` | — / — | — / — | MISSING |
| `gnome-control-center` | 1032 / 574 | 408 / 391 | OK |
| `gnome-calculator` | 1051 / 249 | 136 / 144 | OK |
| `loupe` | — / — | — / — | MISSING |
| `epiphany` | — / — | — / — | MISSING |

The matrix reported `GskCairoRenderer`, zero D-Bus `NoReply` responses, and no fontconfig rebuild. The GTK accessibility warning was absent. The first invocation could not create a runtime directory under the container's read-only `/run/user`; it passed when rerun with `XDG_RUNTIME_DIR=/tmp/lodos-t329-runtime`.

## Applied (T331)

`scripts/pc-guest.sh` now installs `nautilus`, `gnome-console`, `epiphany-browser`, and `loupe` from Debian Trixie. It disables Tracker3 and LocalSearch3 session-bus service files after package installation: Nautilus pulls in TinySPARQL/Tracker, whose miner activation is not useful in this guest. `scripts/pc-phosh-session.sh` exports `WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1` for WebKitGTK inside rootless proot. The session continues to set `GIO_USE_VFS=local`, `GTK_A11Y=none`, and `NO_AT_BRIDGE=1`.

| App | Status | Cold / Warm (ms) |
|---|---|---:|
| `nautilus` | OK | 7181 / 7199 |
| `gnome-text-editor` | OK | 165 / 167 |
| `gnome-console` | OK | 144 / 141 |
| `gnome-control-center` | OK | 408 / 397 |
| `gnome-calculator` | OK | 137 / 143 |
| `loupe` | OK | 137 / 146 |
| `epiphany` | OK | 291 / 236 |

The acceptance matrix reported `no_reply=0` and maximum observed D-Bus wait of 0.48 ms for Nautilus. Its roughly 7.2 s startup persisted after disabling Tracker/LocalSearch activation, and was unchanged by `GIO_USE_VFS=local`; those activators were not the delay source. All seven apps mapped successfully. Epiphany launched with the WebKit sandbox workaround in the inherited session environment. `scripts/pc-app-matrix.sh` now falls back to `/tmp/lodos-run-<uid>` when the host's `XDG_RUNTIME_DIR` cannot accept writes.

## Nautilus 7s (T333)

ROOT_CAUSE: Nautilus spends about 7.0 s before its first Wayland connection; D-Bus, GTK renderer/accessibility, VFS, and Tracker probes did not isolate the blocking initialization step.
FIX: NONE; no specific wait was identified, so changing guest/session behavior would be an unverified workaround. No corresponding Android app-environment change is indicated by this PC evidence.

Evidence (one-run `scripts/pc-app-matrix.sh`; timing is exec-to-mapped-toplevel):

```text
DETAIL app=nautilus bin=nautilus run=1/1 status=OK ms=7172 wl=7044 xdg=7146
DETAIL app=gnome-text-editor bin=gnome-text-editor run=1/1 status=OK ms=172 wl=34 xdg=137
DETAIL app=gnome-console bin=kgx run=1/1 status=OK ms=133 wl=38 xdg=117
DETAIL app=gnome-control-center bin=gnome-control-center run=1/1 status=OK ms=442 wl=134 xdg=418
DBUS_MONITOR nautilus: mapped=7179ms max_wait=0.52ms (:1.3::ListMonitorImplementations) no_reply=0
FONTCONFIG nautilus: rebuilt=False user_cache_files=0 mesa_shader_cache_subdirs=0
AB nautilus GSK_RENDERER=cairo   cold=7164ms warm=7163ms
AB nautilus GSK_RENDERER=ngl     cold=7566ms warm=7280ms
AB nautilus NO_AT_BRIDGE=1       cold=7186ms warm=7163ms
AB nautilus GTK_A11Y=none        cold=7159ms warm=7159ms
AB nautilus GIO_USE_VFS=local    cold=7158ms warm=7216ms
AB nautilus tracker_off          cold=7214ms warm=7165ms
```

## Nautilus stall trace (T336)

PROOT_COLD_MS=7193
BWRAP_COLD_MS=7148
TOP_GAP_MS=7000 CALL=clock_nanosleep(CLOCK_REALTIME,0,{tv_sec=7})
ROOT_CAUSE: `/usr/bin/nautilus` detects guest UID 0 and its root guard explicitly calls `sleep(7)` before `g_application_run`; the guest launchers run applications as UID 0 (`proot -0` / `bwrap --uid 0`).
FIX: NONE; this is Nautilus's intentional root warning delay, and safely removing it requires a non-root guest application identity rather than an unverified sleep override.

Evidence: `scripts/pc-app-matrix.sh` cold start was 7193 ms with proot and 7148 ms with bwrap (same rootfs/session, one cold run; Wayland connect at 7054/7035 ms). `strace -f -tt -T` under bwrap measured the 7000.1 ms sleep in Nautilus PID 132; `strace -k` showed the call stack `nautilus -> sleep@plt -> libc sleep/nanosleep/clock_nanosleep`. Disassembly of the call site confirms `getuid() == 0` branches to the 7-second sleep, then resumes application startup. The sleep begins around 13:50:30.372 and ends around 13:50:37.372; the Wayland socket `/run/host-xdg/wayland-0` connects at 13:50:37.414. D-Bus maximum call latency was below 1 ms, no `NoReply`, and renderer/VFS/Tracker toggles remained around 7.1 s.

---

## Fix tasks

1. **Export `GSK_RENDERER=cairo` (when software/llvmpipe) + `GTK_A11Y=none` + `NO_AT_BRIDGE=1` + `GIO_USE_VFS=local` in session env (`scripts/pc-phosh-session.sh`, `scripts/pc-guest-init.sh`, and Android `GuestSessionService.kt` before `dbus-update-activation-environment --all`).**
   - *Why:* Eliminates the GTK 4.18 double `llvmpipe` EGL init and `mesa_shader_cache_db` storm (cuts cold startup 2.2–7.1x on PC, projected 2–5 s on phone software fallback), silences `org.a11y.Bus` warnings, and prevents `gvfs` D-Bus activation stalls on phone when `nautilus` is installed. Guard `GSK_RENDERER=cairo` so hardware GPU mode (PanVK/Turnip when enabled and verified) can opt into `ngl`/`vulkan`.
   - *Accept idea:* Re-run `scripts/pc-app-matrix.sh`: every OK GTK4 app has `COLD_MS < 500`, zero `Unable to acquire the address of the accessibility bus` warnings in stderr, and `GSK_DEBUG=renderer` reports `GskCairoRenderer`.
2. **Align PC and Phone core app package lists (`scripts/pc-guest.sh` + `ProbeActivity.kt` / rootfs manifest): add `nautilus`, `gnome-console`, `epiphany-browser`, and an image viewer (`loupe` or `eog`).**
   - *Why:* 4 of 7 core apps are missing from `scripts/pc-guest.sh` (`nautilus`, `gnome-console`, `epiphany-browser` exist on phone only; `loupe`/`eog` is missing everywhere), blocking PC-first regression catching for Files, Console, Browser, and Image Viewer. Also verify `nautilus` with `GIO_USE_VFS=local` and `localsearch` disabled so installing `nautilus` does not introduce `gvfs`/Tracker D-Bus stalls.
   - *Accept idea:* `scripts/pc-guest.sh setup && bash scripts/pc-app-matrix.sh` reports `STATUS=OK` for all 7 core apps (`0 MISSING`), with `WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1` verified for `epiphany` on PC too.
3. **Cut `proot` `fstat`/`getdents64` ptrace overhead for desktop sessions (and validate `tawcroot` on phone, follow-up to T322).**
   - *Why:* Even with `GSK_RENDERER=cairo`, `proot` adds +216 ms (+107%) to `gnome-control-center` on PC due to `FILTER_SYSEXIT` trapping on `fstat`/`newfstatat`/`getdents64` from `-0` and `--link2symlink`; on Android ARM64 (`fs` parity 0.03 vs 0.17) this scales to >1 s per launch.
   - *Accept idea:* Desktop-session proot patch or `tawcroot` backend reduces `gnome-control-center` (`cairo`) warm startup from ~418 ms to `< 260 ms` on PC (and measures >=2x speedup in phone T320 matrix).
4. **Ensure `fc-cache -f` runs during rootfs build / post-install and pre-warm or cap Mesa shader cache when hardware GPU (PanVK/Zink) is enabled on phone.**
   - *Why:* PC `/var/cache/fontconfig` hit cleanly (`rebuilt=False`), but fresh rootfs images or newly installed Noto/CJK font packs on phone will trigger expensive per-app font scans under `proot` unless `fc-cache -f` is run at install time; likewise, when hardware GPU (`ngl`/`vulkan`) is active on phone, `mesa_shader_cache_db` creates 52 subdirs + ~2,000 `openat` calls per cold app unless pre-warmed or pointed to a single-file/disabled cache when slower than compile.
   - *Accept idea:* Verify `stat /var/cache/fontconfig/*.cache-*` is non-empty and newer than `/usr/share/fonts` in rootfs build acceptance, and `FONTCONFIG ... rebuilt=False` holds in both PC and phone T320 matrix runs.
5. **Pre-verify D-Bus activation hygiene when `nautilus` / `gvfs` / `at-spi2-core` / `xdg-desktop-portal` are present.**
   - *Why:* Current PC guest avoids 25 s `NoReply` stalls only because those `.service` files are absent; on phone (or once task 2 adds `nautilus`), broken setuid/sandboxed D-Bus activation can stall apps for 25 s. Mask or divert broken session `.service` activators (`at-spi-bus-launcher`, `localsearch-3`) or ensure fast-fail via env vars.
   - *Accept idea:* `dbus-monitor --session` during launch of all 7 apps (including `nautilus` and `epiphany`) shows `no_reply=0` and `max_wait < 500ms`.

---

## Non-root app identity

NONROOT: APP=nautilus STATUS=OK COLD_MS=219
NONROOT: APP=gnome-text-editor STATUS=OK COLD_MS=164
NONROOT: APP=gnome-console STATUS=OK COLD_MS=151
NONROOT: APP=gnome-control-center STATUS=OK COLD_MS=484
NONROOT: APP=gnome-calculator STATUS=OK COLD_MS=147
NONROOT: APP=loupe STATUS=OK COLD_MS=155
NONROOT: APP=epiphany STATUS=OK COLD_MS=325
VERDICT_UID: adopt Running the desktop session as guest uid/gid 1000 (`proot -i 1000:1000` / `bwrap --uid 1000 --gid 1000`) eliminates Nautilus's 7 s UID-0 guard (7181 -> 219 ms cold on proot, 7148 -> 149 ms on bwrap) while keeping all 7 core apps OK (`no_reply=0`, `max_wait=0.04 ms`) and `setup`/apt on fake uid 0.

### Mechanism & Upstream Reference

- **Reuse (`termux/proot-distro`):** `proot-distro login --user <user>` looks up the target user's UID, GID, and home directory from guest `/etc/passwd`, sets `HOME`/`USER`/`LOGNAME`, and uses PRoot identity translation (`--change-id=<uid>:<gid>` / `-i`) rather than `su -` inside the container (avoiding missing `/dev/tty` and environment loss).
- **Implementation:** `scripts/pc-guest.sh setup` idempotently provisions guest user `lodos` (`uid=1000`, `gid=1000`, `HOME=/home/lodos`) while always forcing `GUEST_UID=0` / `APP_UID=0` for `setup`/`apt`. At runtime, `GUEST_UID` / `APP_UID` (default `0`) selects `proot -i 1000:1000` or `bwrap --unshare-user --uid 1000 --gid 1000` with `HOME=/home/lodos`, `USER=lodos`, `LOGNAME=lodos`. `scripts/pc-app-matrix.sh` forwards `APP_UID` to `scripts/pc-guest.sh` (default unchanged = `0`).
- **Sockets & `XDG_RUNTIME_DIR`:** Host `$RUN` stays mode `0700` (no `chmod 777`). Inside the guest, PRoot `fake_id0` (`override_stat_owner`) and `bwrap --unshare-user --uid 1000 --gid 1000` both map host-user-owned files to `1000:1000`, so `/run/host-xdg` appears as `drwx------ lodos:lodos`, `wayland-0` and `lodos-wl` connect cleanly, and `dbus-run-session` `SO_PEERCRED` matches `uid=1000`.
- **Android follow-up note (`elogind`):** Under `uid=1000`, `elogind` exits because `/run/systemd/seats` appears owned by `1000:1000` instead of `0:0` and `org.freedesktop.login1.conf` restricts owning `org.freedesktop.login1` to `root`. `phosh` still starts in `0.41 s` and all 7 apps launch without delay (`no_reply=0`), because system-bus `StartServiceByName` fails fast; if Android needs `login1` for lockscreen/power integration, keep system daemons separate or adapt `login1` policy in the Android task.

### Measurements (`APP_UID=1000`, 3 runs per app)

| App | UID 0 `proot` (T331) Cold / Warm | UID 1000 `proot` Cold / Warm | UID 1000 `bwrap` Cold / Warm | Status |
|---|---:|---:|---:|---|
| `nautilus` | 7181 / 7199 ms | **219 / 201 ms** | **149 / 179 ms** | OK |
| `gnome-text-editor` | 165 / 167 ms | 164 / 180 ms | 230 / 174 ms | OK |
| `gnome-console` | 144 / 141 ms | 151 / 147 ms | 113 / 142 ms | OK |
| `gnome-control-center` | 408 / 397 ms | 484 / 443 ms | 228 / 204 ms | OK |
| `gnome-calculator` | 137 / 143 ms | 147 / 162 ms | 144 / 136 ms | OK |
| `loupe` | 137 / 146 ms | 155 / 157 ms | 120 / 129 ms | OK |
| `epiphany` | 291 / 236 ms | 325 / 295 ms | 252 / 241 ms | OK |

---

## Basic apps (T350)

BASIC: APP=nautilus STATUS=OK COLD_MS=200
BASIC: APP=gnome-text-editor STATUS=OK COLD_MS=183
BASIC: APP=gnome-console STATUS=OK COLD_MS=174
BASIC: APP=gnome-control-center STATUS=OK COLD_MS=504
BASIC: APP=gnome-calculator STATUS=OK COLD_MS=145
BASIC: APP=loupe STATUS=OK COLD_MS=152
BASIC: APP=epiphany STATUS=OK COLD_MS=322
BASIC: APP=firefox-esr STATUS=OK COLD_MS=984
BASIC: APP=libreoffice-writer STATUS=OK COLD_MS=276
BASIC: APP=papers STATUS=OK COLD_MS=191
BASIC: APP=file-roller STATUS=OK COLD_MS=123

### Packages & Env Fixes Applied (PC)

- **Packages added to `scripts/pc-guest.sh` (`PKGS`, Debian Trixie, `--no-install-recommends`):** `firefox-esr` (`153.8.0esr-1~deb13u1`), `libreoffice-writer` (`4:26.8.3.1-0+deb13u1`), `libreoffice-gtk3` (`4:26.8.3.1-0+deb13u1`), `papers` (`48.3-1`, with `evince` fallback in `scripts/pc-app-matrix.sh`), `file-roller` (`44.5-1`). `libreoffice-writer` does not depend on a GTK VCL plugin under `--no-install-recommends` (`Enhances:` only); without `libreoffice-gtk3`, LibreOffice cannot speak native Wayland when `xwayland=false`.
- **Firefox content sandbox under proot:** Without `MOZ_DISABLE_CONTENT_SANDBOX=1`, the parent browser window maps, but every spawned content process crashes immediately with `SIGSEGV` (`[GFX1]: no fonts - init: 1 fonts: 16 loader: 0`; `process ... exited on signal 11`). Exporting `MOZ_DISABLE_CONTENT_SANDBOX=1` and `MOZ_ENABLE_WAYLAND=1` keeps `forkserver`, `socket`, `rdd`, `utility`, and all `tab` processes alive with zero stderr warnings.
- **LibreOffice VCL plugin:** Exporting `SAL_USE_VCLPLUGIN=gtk3` with `libreoffice-gtk3` opens `Untitled 1 — LibreOffice Writer` natively on Wayland in 276 ms cold / 306 ms warm (the single `Failed to open display` line on stderr is from the `oosplash` X11 splash wrapper before `soffice.bin` connects to Wayland).
- **`papers` & `file-roller`:** Both are GTK4/libadwaita apps that inherit `GSK_RENDERER=cairo` and map cleanly with zero stderr warnings (191 ms and 123 ms cold).
- **Applied in:** `scripts/pc-guest.sh` (`guest_env`), `scripts/pc-phosh-session.sh`, and `scripts/pc-guest-init.sh` (`session-env`).
- **D-Bus & fontconfig (`firefox-esr`, slowest app):** `max_wait=0.32ms`, `no_reply=0`, `fc_rebuilt=False`.

### Android Session Follow-up (`GuestSessionService.kt`)

Android `GuestSessionService.kt` currently exports GTK4/WebKitGTK env vars (`GSK_RENDERER`, `WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1`, etc.) but does not yet set Firefox or LibreOffice env vars. When those packages are enabled on Android (also installing `libreoffice-gtk3` alongside `libreoffice-writer` under `--no-install-recommends`), add:

APP_ENV_DONE: MOZ_ENABLE_WAYLAND=1
APP_ENV_DONE: MOZ_DISABLE_CONTENT_SANDBOX=1
APP_ENV_DONE: SAL_USE_VCLPLUGIN=gtk3

## T364 tawcroot basic apps

RUNNER=tawcroot APP=nautilus STATUS=OK COLD_MS=32232 WARM_MS=7193
RUNNER=tawcroot APP=gnome-text-editor STATUS=OK COLD_MS=299 WARM_MS=317
RUNNER=tawcroot APP=gnome-console STATUS=OK COLD_MS=142 WARM_MS=196
RUNNER=tawcroot APP=gnome-control-center STATUS=OK COLD_MS=368 WARM_MS=348
RUNNER=tawcroot APP=gnome-calculator STATUS=OK COLD_MS=175 WARM_MS=155
RUNNER=tawcroot APP=loupe STATUS=OK COLD_MS=194 WARM_MS=173
RUNNER=tawcroot APP=epiphany STATUS=OK COLD_MS=443 WARM_MS=367
RUNNER=tawcroot APP=firefox-esr STATUS=OK COLD_MS=1033 WARM_MS=1011
RUNNER=tawcroot APP=libreoffice-writer STATUS=OK COLD_MS=309 WARM_MS=316
RUNNER=tawcroot APP=papers STATUS=OK COLD_MS=248 WARM_MS=229
RUNNER=tawcroot APP=file-roller STATUS=OK COLD_MS=144 WARM_MS=144
RUNNER=proot APP=nautilus STATUS=OK COLD_MS=172 WARM_MS=179
RUNNER=proot APP=gnome-text-editor STATUS=OK COLD_MS=154 WARM_MS=163
RUNNER=proot APP=gnome-console STATUS=OK COLD_MS=129 WARM_MS=130
RUNNER=proot APP=gnome-control-center STATUS=OK COLD_MS=397 WARM_MS=399
RUNNER=proot APP=gnome-calculator STATUS=OK COLD_MS=149 WARM_MS=141
RUNNER=proot APP=loupe STATUS=OK COLD_MS=139 WARM_MS=148
RUNNER=proot APP=epiphany STATUS=OK COLD_MS=334 WARM_MS=299
RUNNER=proot APP=firefox-esr STATUS=OK COLD_MS=999 WARM_MS=901
RUNNER=proot APP=libreoffice-writer STATUS=OK COLD_MS=323 WARM_MS=263
RUNNER=proot APP=papers STATUS=OK COLD_MS=167 WARM_MS=157
RUNNER=proot APP=file-roller STATUS=OK COLD_MS=124 WARM_MS=117

SUMMARY tawcroot_ok=11/11 proot_ok=11/11
GAP nautilus: tawcroot guest runs as fake-root uid 0; Nautilus root guard adds about 7 s (cold 32232 ms, warm 7193 ms vs proot 172/179 ms).
VERDICT=proot-stays: tawcroot maps all 11 apps, but its fake-root identity triggers Nautilus's multi-second startup guard; proot as uid 1000 avoids it.

## T367 tawcroot uid1000 matrix

RUNNER=tawcroot APP=nautilus STATUS=OK COLD_MS=142 WARM_MS=137
RUNNER=tawcroot APP=gnome-text-editor STATUS=OK COLD_MS=154 WARM_MS=143
RUNNER=tawcroot APP=gnome-console STATUS=OK COLD_MS=97 WARM_MS=105
RUNNER=tawcroot APP=gnome-control-center STATUS=OK COLD_MS=219 WARM_MS=198
RUNNER=tawcroot APP=gnome-calculator STATUS=OK COLD_MS=110 WARM_MS=118
RUNNER=tawcroot APP=loupe STATUS=OK COLD_MS=137 WARM_MS=122
RUNNER=tawcroot APP=epiphany STATUS=NO_WINDOW COLD_MS=- WARM_MS=-
RUNNER=tawcroot APP=firefox-esr STATUS=OK COLD_MS=761 WARM_MS=764
RUNNER=tawcroot APP=libreoffice-writer STATUS=OK COLD_MS=210 WARM_MS=206
RUNNER=tawcroot APP=papers STATUS=OK COLD_MS=125 WARM_MS=128
RUNNER=tawcroot APP=file-roller STATUS=OK COLD_MS=91 WARM_MS=99
RUNNER=proot APP=nautilus STATUS=OK COLD_MS=172 WARM_MS=179
RUNNER=proot APP=gnome-text-editor STATUS=OK COLD_MS=154 WARM_MS=163
RUNNER=proot APP=gnome-console STATUS=OK COLD_MS=129 WARM_MS=130
RUNNER=proot APP=gnome-control-center STATUS=OK COLD_MS=397 WARM_MS=399
RUNNER=proot APP=gnome-calculator STATUS=OK COLD_MS=149 WARM_MS=141
RUNNER=proot APP=loupe STATUS=OK COLD_MS=139 WARM_MS=148
RUNNER=proot APP=epiphany STATUS=OK COLD_MS=334 WARM_MS=299
RUNNER=proot APP=firefox-esr STATUS=OK COLD_MS=999 WARM_MS=901
RUNNER=proot APP=libreoffice-writer STATUS=OK COLD_MS=323 WARM_MS=263
RUNNER=proot APP=papers STATUS=OK COLD_MS=167 WARM_MS=157
RUNNER=proot APP=file-roller STATUS=OK COLD_MS=124 WARM_MS=117

SUMMARY tawcroot_ok=10/11 proot_ok=11/11 nautilus_cold_ms=142
VERDICT=proot-stays: tawcroot -i 1000:1000 cuts Nautilus cold startup from 32232 ms to 142 ms and is faster on several apps, but Epiphany produced no window in all three tawcroot runs while proot mapped all 11 apps on the same rootfs.


## T368 tawcroot epiphany

ROOT_CAUSE=Unresolved: observed libportal D-Bus connection-closed critical followed by Epiphany exit, but no syscall-level cause. The tested unshare(CLONE_FS) change in syscalls_control.c:handle_unshare does not fix it.

RUNNER=tawcroot APP=nautilus STATUS=OK COLD_MS=121 WARM_MS=136
RUNNER=tawcroot APP=gnome-text-editor STATUS=OK COLD_MS=156 WARM_MS=141
RUNNER=tawcroot APP=gnome-console STATUS=OK COLD_MS=103 WARM_MS=98
RUNNER=tawcroot APP=gnome-control-center STATUS=OK COLD_MS=208 WARM_MS=212
RUNNER=tawcroot APP=gnome-calculator STATUS=OK COLD_MS=112 WARM_MS=107
RUNNER=tawcroot APP=loupe STATUS=OK COLD_MS=122 WARM_MS=111
RUNNER=tawcroot APP=epiphany STATUS=NO_WINDOW COLD_MS=- WARM_MS=-
RUNNER=tawcroot APP=firefox-esr STATUS=OK COLD_MS=773 WARM_MS=759
RUNNER=tawcroot APP=libreoffice-writer STATUS=OK COLD_MS=200 WARM_MS=212
RUNNER=tawcroot APP=papers STATUS=OK COLD_MS=117 WARM_MS=116
RUNNER=tawcroot APP=file-roller STATUS=OK COLD_MS=106 WARM_MS=106

SUMMARY tawcroot_ok=10/11
