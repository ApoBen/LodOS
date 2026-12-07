# Flatpak in proot: fake bwrap spike (T274)

Scope: can `flatpak --user` install and run an app in the proot guest when bwrap cannot use user namespaces (phone: none). Research + prototype only. Throwaway rootfs `build/spike-rootfs-t274`; shared `build/pc-rootfs` untouched. Raw output: `flatpak-proot.log`. Shim: `tools/flatpak-bwrap-shim/` (`bwrap`, `selftest.sh`).

## Reuse scan

Checked 2026-12-02 (`gh` metadata; WebSearch for bwrap/proot/flatpak shims found no drop-in).

- https://github.com/Droid-Deck/DroidDeck — GPL-3.0, pushed 2026-12-01. Android SteamOS-style launcher with the closest prior art: `tools/linuxfs/overlay/usr/local/bin/droiddeck-bwrap` (548-line Python `FLATPAK_BWRAP` shim, no userns) and `docs/development/flatpak.md`. Its design: direct run when nothing is remapped; otherwise a tree of links/binds under a cache dir run by a proot of its own, started by the Android launcher (`BwrapSpawner.kt`) over an abstract socket. It notes that a nested proot works but is about 30x slower. Fit: design reference; **not reused as code** (tied to its launcher socket and Kotlin spawner). Candidate to vendor later if the spawner is needed.
- https://github.com/flatpak/flatpak — LGPL-2.1, pushed 2026-12-01. Upstream flatpak; `FLATPAK_BWRAP` hook used unmodified. Fit: yes (already the runner).
- https://github.com/containers/bubblewrap — pushed 2026-11-25; GitHub shows license "Other" (not verified here). Upstream bwrap: needs userns or setuid, no proot mode. Fit: reference for the argv subset only; no.
- https://github.com/termux/proot-distro — GPL-3.0, pushed 2026-12-01. Termux proot manager; no flatpak support. Fit: reference for proot flags only.
- https://github.com/RuriOSS/rurima — MIT, pushed 2026-11-30. Runs containers without root or kernel features. Not tested here; possible sandbox runner, not a flatpak shim. Fit: maybe later.
- https://github.com/durnster/proot-apps — GPL-3.0, last push 2025-05-01 (stale). Proot app bundles, no flatpak. Fit: no.

Decision: wrote a small shim (`tools/flatpak-bwrap-shim/bwrap`, GPL-3.0-or-later, ~90 lines bash) because the only existing shim is coupled to the DroidDeck launcher. Worth revisiting: DroidDeck's `droiddeck-bwrap` is the upgrade path if the full translator is needed.

## Attempts

Setup: Debian 13 guest (`build/spike-rootfs-t274`), flatpak 1.16.6 from apt. Real `/usr/bin/bwrap` moved to `bwrap.real` (phone-like). Guest commands run through `scripts/spike-sandbox.sh` (R78). Proot runs as `proot -0 -r /`.

1. Install flatpak under proot: OK. Install-time triggers (desktop-database, gtk-icon-cache, mime-database) fail with `Failed to execute child process "bwrap"`. Expected, since bwrap is absent. Log: `flatpak-proot.log`.
2. `flatpak --user remote-add --if-not-exists flathub ...`: OK. Catalogue reachable (3568 apps).
3. Smallest runnable app found: `cc.spek.Spek` (9.2 MB download, freedesktop 25.08 runtime + GL + Locale). Installed under proot: OK.
4. `flatpak run` with a logging FLATPAK_BWRAP: flatpak runs `ldconfig` through bwrap first (`--args <fd>`, ~300 argv items: `--ro-bind-fd`, `--bind-fd`, `--ro-bind-data`, `--symlink`, `--proc`, `--dev`, `--unshare-*`, `--setenv`, `--lock-file`). Fails with `error: ldconfig failed, exit status 25344` (exit 99 from the log shim).
5. Shim v1 (translate binds to `proot -b`, symlinks/dirs physical in the rootfs, env via `env -i`, cwd via `-w`). After two fixes (`--` not accepted by proot; `--dir`, `--disable-userns`): `flatpak --user run --command=/bin/sh cc.spek.Spek -c "echo ok-from-app"` prints `ok-from-app`, rc 0.
6. **Fork hang under nested proot.** The shim's proot runs inside the guest proot. Any fork in the app hangs. `echo A; /usr/bin/true` prints `A` and then stalls. `exec /usr/bin/true` and builtins work. Of about 13 runs that fork, one finished and the rest timed out, including 4 of 4 with `PROOT_NO_SECCOMP=1`. In the stuck state the forked child and its proot tracer are both in ptrace-stop (`t`). Outer proot's `proot info: vpid 1: terminated with signal 15` appears only after our kill. This is nested ptrace, not a shim logic bug.
7. **Same shim, no outer proot** (bwrap sandbox only, `scripts/spike-sandbox.sh` plus `FLATPAK_BWRAP`): pipelines, `/usr/bin/true` fork, and `ls /app/bin` all pass, rc 0. `spek` starts through the sandbox and reaches GTK init: `Unable to initialize GTK+, is DISPLAY set properly?` (no display in the test). GLib warns `getpwuid_r(): failed due to unknown user id (1000)`: cosmetic, no passwd entry.
8. `tools/flatpak-bwrap-shim/selftest.sh build/spike-rootfs-t274` (argv via `--args` fd, `--setenv`, `--chdir`, `--dir`, `--symlink`, `--ro-bind-data`): `SHIM_SELFTEST=ok`.

Implication for the phone: the guest is always under a proot, so a shim that spawns its own proot inside the session deadlocks on fork. The DroidDeck layout avoids this: the spawner runs outside the session proot and the shim only forwards argv and fds to it.

Not tried: GUI (needs a display; no host X or Wayland socket was touched, per R78); aarch64 runtime; PanVK/Turnip; `flatpak run` with `--share=network` and portals; `--info-fd` / `--sync-fd` semantics (ignored by the shim).

## GPU note

The test runtime is `org.freedesktop.Platform.GL.default` 25.08 (x86_64 Mesa). On the phone, Flathub's Mesa has Turnip only for DRM; Adreno on Android uses KGSL (DroidDeck's finding). LodOS (PanVK/Turnip, `ai.md` GPU path) would need the GL extension rebuilt or the rootfs's own `libvulkan_freedreno.so` bound in, as DroidDeck does. Not tested here; the spike did no GL or Vulkan work.

## Security note

The shim is **not a sandbox**. It has no namespaces, no seccomp, no read-only enforcement (`--ro-bind` becomes a plain bind), and it ignores `--unshare-*`, `--new-session`, `--cap-drop` and `--die-with-parent`. An app run through it sees the whole guest rootfs and network, like a native process. Use it only where the app is trusted, and never present it as isolation. The spike ran only inside the T278 bwrap sandbox, and all processes it started were killed by PID.

VERDICT: partial
Next step: a host-side spawner outside the guest proot (DroidDeck's `BwrapSpawner` pattern). The shim forwards argv and fds to it over a unix socket; the spawner starts the sandbox tree in a sibling proot. Measure fork and pipeline reliability there before any GUI work.

## T403 spawner

Vendored DroidDeck's GPL-3.0 `droiddeck-bwrap` at `8cf1e60cc2672782c2f85f9bc6bbf0e7d4d89946`; its LodOS adaptation forwards bwrap argv, environment, operations, and stdio descriptors over a path Unix socket. The PC host server executes in a sibling proot with the PC guest flags, without host `/proc` or `/run/user` binds. The current PoC handles bind operations and the requested dev/proc options; it does not enforce read-only binds or implement the full bwrap operation set.

SPAWN_OK=1 EXIT_PASSTHROUGH=1 SPAWN_MS_AVG=42
FLATPAK_RUN=skip
NEXT=Implement the app-side Kotlin socket spawner, then repeat the fork and Flatpak runtime checks on the phone.

## T406 real run

FLATPAK_RUN=ok
RUN_MS=341
UNSUPPORTED_BWRAP_OPS=--ro-bind(read-only enforcement),--tmpfs(private empty filesystem semantics)
NEXT=Wire the socket client into the LodOS app-side spawner; keep this PC path as a regression check.
