# tawcroot (wmww/tawc) LodOS patches

Upstream: https://github.com/wmww/tawc (tawcroot/ subdirectory)
Pinned commit: `a49a4075228f4801dadc1eee584aed33fe8ea4ce`.

## 0001-tawcroot-chdir-to-rootfs-when-cwd-outside-view-main.patch

- **Target:** tawc main `c031f3d2092826aae9e15c62e41e51706386f7ed` (2026-12-01). Same fix as the patch below, rebased: the call goes in `prod_main` after `tawcroot_rootfs_init()`, before `tawcroot_exec_handler_perform()`. The cwd helpers moved to `path.c`/`path_walk.c`, but `tawcroot_cwd_to_guest_abs` and `tawcroot_rootfs_host_path` still exist there.
- **Still needed on main:** yes. Without the patch, `(cd / && tawcroot -r ROOTFS -- /bin/sh -c pwd)` prints `getcwd() failed` (spike: `TAWCROOT_FAIL pwd`, exit 0). With it, prints `/`.
- **How tested:** `TAWC_COMMIT=c031f3d2092826aae9e15c62e41e51706386f7ed TAWC_NO_PATCH=1 scripts/tawcroot-spike.sh` shows the failure; the same command without `TAWC_NO_PATCH` applies this patch, builds, and gives `TAWCROOT_OK pwd => /`. The spike script picks this patch only for non-a49a407 commits.
- **Upstreamable:** yes, same reason as the a49a407 entry. Issue draft: `docs/upstream/tawc-issue.md` (not posted).

## 0001-tawcroot-chdir-to-rootfs-when-cwd-outside-view.patch (pin a49a407)

- **What changed:** `tawcroot/src/main.c` (`prod_main`). After the rootfs and binds are set up and before the guest is loaded, the launcher checks whether its inherited host cwd maps into the guest view (`tawcroot_cwd_to_guest_abs`). If it does not, it calls a raw `chdir()` to the canonical rootfs path, so the guest starts in `/`. A cwd that already maps into the view is kept. The chdir runs before the seccomp filter is installed, so it is not trapped.
- **Why:** tawcroot does not change the kernel cwd on guest entry. A launcher started from a host path outside the rootfs (for example `/`) gives a guest whose `getcwd()` returns ENOENT. Login shells then print `getcwd() failed: No such file or directory`, and `pwd` and Python `os.getcwd()` fail. Reproduce: `(cd / && tawcroot -r ROOTFS -- /bin/sh -c pwd)` before the patch prints the error.
- **How tested:** `scripts/tawcroot-spike.sh` on PC x86_64 with `build/pc-rootfs`. Before the patch: `TAWCROOT_FAIL pwd` (getcwd ENOENT). After: `TAWCROOT_OK pwd => /`. apt-get, dpkg, python3 ssl, `/proc/self/fd` and the fork/exec loop still pass. The patch was also verified on a clean pin: revert, let the spike apply it, rebuild with `make -C tawcroot tawcroot` (`-Werror` clean), run again.
- **Upstreamable:** yes. It is a generic fix for guests started with a cwd outside the root, and it does not depend on LodOS. It is a 13-line change. Before submitting upstream, check the tawc CONTRIBUTING rules and the project's test layout (`tawcroot/test.sh`), and add a handler or integration test if upstream requires one.

## 0002-tawcroot-drop-invalid-virtual-scm-credentials.patch (pin a49a407)

- **What changed:** `sendmsg` copies outgoing ancillary data, removes `SOL_SOCKET/SCM_CREDENTIALS`, and passes all other control messages through. Kernel-generated credentials remain available to receivers that enable `SO_PASSCRED`.
- **Why:** fake-root guests report uid/gid 0 while running as the host app uid. The kernel rejects explicitly supplied virtual-root credentials with EINVAL, breaking D-Bus AF_UNIX traffic and the Phosh session.
- **How tested:** `ARCH=x86_64 scripts/build-tawcroot.sh` builds cleanly. `APP_UID=1000 PC_APP_MATRIX_RUNNER=tawcroot PC_APP_MATRIX_ROOTFS=build/t360-rootfs-a2b scripts/pc-app-matrix.sh` records Phosh ready and successful GTK toplevel commits for four applications. The corresponding proot run records the same four apps; results are in `docs/research/proot-overhead.md`.
- **Upstreamable:** yes; this is generic fake-root credential handling. For control buffers containing `SCM_CREDENTIALS`, the implementation uses a 512-byte local copy and returns EINVAL if that specific buffer is larger; other large control buffers pass through unchanged.

## What

0001 (pin a49a407) and its rebase for main c031f3d: when the inherited host cwd is outside the guest view, the launcher chdirs to the rootfs before loading the guest.

0002 (pin a49a407): outgoing `sendmsg` copies its ancillary-data buffer and removes only `SOL_SOCKET/SCM_CREDENTIALS`; all other control messages, including `SCM_RIGHTS`, are preserved. If the receiver enabled `SO_PASSCRED`, the kernel attaches credentials that match the real caller.

## Why

Without it, guest shells fail `getcwd()` with ENOENT (`pwd`, Python `os.getcwd()`).

With fake-root identity, a guest sees uid/gid 0 but the kernel still runs the process as the host app uid. D-Bus sends explicit uid/gid 0 in `SCM_CREDENTIALS`, which the kernel rejects with EINVAL. This prevented session-bus clients from working in a tawcroot Phosh session.

## Test

`scripts/tawcroot-spike.sh`: before the patch `TAWCROOT_FAIL pwd`; after it `TAWCROOT_OK pwd => /`. Details above.

For 0002, `ARCH=x86_64 scripts/build-tawcroot.sh` builds cleanly. `APP_UID=1000 PC_APP_MATRIX_RUNNER=tawcroot PC_APP_MATRIX_ROOTFS=build/t360-rootfs-a2b scripts/pc-app-matrix.sh` starts Phosh (`Phosh ready after 0.27s`) and maps four GTK clients with no credential EINVAL. Proot and tawcroot matrices each recorded three launches for gnome-text-editor, gnome-console, gnome-calculator, and loupe in `docs/research/proot-overhead.md`.

## Upstreamable

Yes (UPSTREAM.md row `tawc`). Issue draft `docs/upstream/tawc-issue.md`, not posted.

For 0002, yes: generic fake-root credential handling for AF_UNIX clients. The current implementation uses a 512-byte local ancillary-data buffer only when the buffer contains credentials; larger credential-bearing control buffers return EINVAL. The patch is wired by `scripts/build-tawcroot.sh` through its existing `patches/tawc/*.patch` loop.

## 0003-tawcroot-guest-identity-option.patch (pin a49a407)

- **What changed:** Adds `-i UID:GID` and seeds tawcroot's virtual identity before the guest starts. Identity syscalls and groups report those IDs; stat-family decoration reports the selected IDs for guest files. Without `-i`, the initial virtual identity remains root.
- **Why:** Nautilus checks whether it is running as root and delays startup by about seven seconds. `proot -i 1000:1000` avoids that guard; tawcroot needs matching virtual IDs without changing real process credentials.
- **How tested:** `ARCH=x86_64 scripts/build-tawcroot.sh`; then `tawcroot -i 1000:1000 -r build/t360-rootfs-a2b -- /usr/bin/id` reports uid/gid 1000, default mode reports uid 0, and `stat -c %u /home/lodos` under `-i` reports 1000.
- **Upstreamable:** yes; this is a general guest identity option matching proot semantics, independent of LodOS.

## 0004-tawcroot-allow-unshare-clone-fs.patch (pin a49a407) — REMOVED 2026-12-02 (review: ineffective, not applied)

- **What changed:** `syscalls_control.c` forwards `unshare(CLONE_FS)` to the kernel and continues returning EPERM for other unshare flags.
- **Why:** WebKit subprocess startup may request a private filesystem context; this operation does not create a namespace. tawcroot's namespace denials otherwise reject it.
- **How tested:** `ARCH=x86_64 scripts/build-tawcroot.sh` builds. Repeated PC matrix runs still fail Epiphany (`NO_WINDOW`) after a libportal critical reporting a closed session D-Bus connection. Allowing `CLONE_FS` did not change the failure; this patch is an ineffective diagnostic experiment, not an established fix.
- **Upstreamable:** no; the proposed cause was not confirmed and the change did not resolve the reproducer.

## 0005-tawcroot-swallow-fchmod-eacces-on-memfd.patch (pin a49a407)

- **What changed:** `tawcroot/src/syscalls_fs.c` (`handle_fchmod`, `fd_is_memfd`). When `fchmod(fd, mode)` returns `EPERM` or `EACCES`, swallow it to `0` not only for virtual `euid == 0` but also when `/proc/self/fd/<fd>` resolves to `/memfd:*`.
- **Why:** `tawcroot` emulates `/dev/shm` with `memfd_create` (`shm.c`), and Android SELinux denies `setattr` (`fchmod`) on `memfd`s with `EACCES` even for the owning process. Under `-i 1000:1000` (`euid != 0`), `handle_fchmod` forwarded that `EACCES` to `phoc`, causing `wlroots` `allocate_shm_file_pair()` (`fchmod(rw_fd, 0)`) to fail for both `wlr_linux_dmabuf_v1` (format table) and `wlr_keyboard` (keymap). Without `zwp_linux_dmabuf_v1`, `glmark2-es2-wayland` (zink/PanVK) logged `zink: could not create swapchain` and produced zero Wayland commits. Reproduce: `ZC_CLIENT=glmark2 bash scripts/phone-app-zc.sh` before the patch logs `Failed to allocate shm file for format table` in `phoc` and `zink: could not create swapchain` in `build/t389/glmark.log`.
- **How tested:** `ARCH=aarch64 bash scripts/build-tawcroot.sh` and `ARCH=x86_64 bash scripts/build-tawcroot.sh` build cleanly; `bash orch/accept/T419.sh` (`ZC_CLIENT=glmark2 bash scripts/phone-app-zc.sh`) passes with `LODOS_NODRM linux-dmabuf v3 global (67 formats)`, `APP_ZC_DMABUF=1406`, `APP_SHM_COPY=0`, `FPS_APP=50`, `CRASH=0`.
- **Upstreamable:** yes; `tawcroot` already emulates `/dev/shm` via `memfd_create` for Android SELinux compatibility (`shm.c`), so swallowing Android SELinux `fchmod` denials on `memfd`s under `-i` matches its existing `euid == 0` behavior and unblocks `shm_open`+`fchmod` callers (e.g. `wlroots`).

## 0006-tawcroot-so-peercred-uses-virtual-identity.patch (pin a49a407)

- **What changed:** `tawcroot/src/syscalls_socket.c` (`handle_getsockopt`). When rewriting `SOL_SOCKET`/`SO_PEERCRED` credentials for a peer running under the same real host uid, read the active guest virtual identity via `tawcroot_identity_get(&id)` and report `id.euid`/`id.egid` instead of hardcoded `0`.
- **Why:** Patch `0003` added `-i UID:GID` (used as `-i 1000:1000` by LodOS desktop sessions), but `handle_getsockopt` still rewrote `SO_PEERCRED` to `uid=0, gid=0`. Servers that authenticate AF_UNIX peers via `SO_PEERCRED` (notably `Xwayland`'s `LocalUser` check) saw `getuid() == 1000` locally while `SO_PEERCRED` returned `0`, rejecting both `phoc`'s XWM connection (`XCB connect failed: 1`) and every X11 client (`Authorization required, but no authorization protocol specified`). Reproduce: launch `phoc` with `xwayland=true` under `tawcroot -i 1000:1000` and start an X11 client on `DISPLAY=:0`; before this patch `Xwayland` rejects both `phoc` and the client, and `getsockopt(SO_PEERCRED)` on a `socketpair` returns `uid=0, gid=0`.
- **How tested:** `git -C third_party/src/tawc checkout -- . && ARCH=aarch64 bash scripts/build-tawcroot.sh && ARCH=x86_64 bash scripts/build-tawcroot.sh` both apply cleanly and build `-Werror`-clean; tested on phone (POCO X7 Pro) in the app `tawcroot -i 1000:1000` Phosh session with `xwayland=true`: `phoc` connected without `XCB connect failed`, `Xwayland` started cleanly, and `krita` connected to `DISPLAY=:0` without authorization errors.
- **Upstreamable:** yes; extends `0003` (`-i UID:GID`) consistently to `SO_PEERCRED` without altering behavior when `-i` is omitted (`id.euid == 0`).

## 0007-tawcroot-uname-nodename-from-etc-hostname.patch (pin a49a407)

- **What changed:** `tawcroot/src/syscalls_control.c` (`handle_uname`, `tawcroot_control_register`). Traps `TAWC_SYS_uname`, executes the host `uname` syscall into a local buffer, and when `tawcroot_rootfs_fd >= 0` reads `/etc/hostname` via `tawcroot_path_translate` and copies the trimmed first token (up to 64 bytes) into `nodename` before copying the struct back to the guest.
- **Why:** On Android, the kernel `uname` nodename is `localhost` and `/proc/sys/kernel/hostname` is denied by SELinux, causing `hostname`, `uname -n`, and bash `\h` in desktop terminals to show `localhost` instead of the guest `/etc/hostname` (`lodos`). Reproduce: run `tawcroot -i 1000:1000 -r ROOTFS -- /bin/uname -n` on a rootfs whose `/etc/hostname` differs from the host; without this patch it returns the host's nodename (`localhost` on Android).
- **How tested:** `ARCH=aarch64 bash scripts/build-tawcroot.sh` and `ARCH=x86_64 bash scripts/build-tawcroot.sh` build cleanly (`-Werror -Wframe-larger-than=1024`); verified `build/tawcroot/x86_64/tawcroot -i 1000:1000 -r $PWD/build/pc-rootfs -- /bin/uname -n` outputs the guest `/etc/hostname` value rather than the host machine's hostname, and verified on phone via `scripts/phone-sudo-test.sh` (`HOSTNAME=lodos`).
- **Upstreamable:** yes; standard rootfs container behavior matching `/etc/hostname` without altering behavior when `/etc/hostname` is absent or no rootfs is configured.

## 0008-tawcroot-unprivileged-chown-to-own-ids-noop.patch (pin a49a407)

- **What changed:** `tawcroot/src/syscalls_fs.c`. New helper `chown_to_own_ids()`. In `handle_fchown` and `handle_fchownat`, the unprivileged branch (virtual euid != 0) now fakes success when the requested uid is -1 or the virtual euid, and the requested gid is -1, the virtual egid, or a virtual supplementary group. Validation is unchanged (fd check in `handle_fchown`, existence probe in `handle_fchownat`). Other requests still forward to the host. The RO-bind EROFS check and the hardlink-token branch are unchanged.
- **Why:** The guest runs as the host app uid (for example u0_aNNN), but its virtual ids are 1000:1000. A chown to its own ids gets EPERM from the host. GnuPG does this in `flatpak --user remote-add`, which fails with `fchown: Operation not permitted`. The kernel treats chown to the owner's own ids as a no-op. Reproduce: `os.fchown(fd, os.getuid(), os.getgid())` in the guest with `-i 1000:1000` raises EPERM on the original build.
- **How tested:** `ARCH=aarch64 scripts/build-tawcroot.sh` builds. Phone: see the NOTES in orch/tasks/T462.md for the exact output (`os.fchown` own ids OK, `os.chown(path, 0, 0)` still EPERM, flatpak remote-add).
- **Upstreamable:** yes, generic fake-root semantics for an unprivileged virtual identity. Matches the kernel's no-op rule for a chown to the owner's own ids.

## 0009-tawcroot-open_tree-enosys-for-emulated-hardlinks.patch (pin a49a407)

- **What changed:** `tawcroot/include/sysnr.h` (`TAWC_SYS_open_tree` = 428), `tawcroot/src/syscalls_fs.c` (`tawcroot_fs_register`): trap `open_tree` and answer ENOSYS via `tawcroot_deny_enosys`, same as `openat2`/`fchmodat2`.
- **Why:** libglnx `glnx_chaseat` (used by flatpak 1.16 `flatpak_deploy_get_metadata_fd`) opens every path segment with `open_tree(dirfd, name, OPEN_TREE_CLOEXEC|AT_SYMLINK_NOFOLLOW)`. It was untrapped (BPF default is allow), so the kernel opened the raw token symlink of an emulated hardlink (ostree checkout hardlinks repo objects), bypassing the `O_PATH|O_NOFOLLOW` object redirect in `handle_openat`. `statx` then reports a symlink and the chase fails with `followed too many symlinks: Too many levels of symbolic links`. glnx falls back to `openat(O_PATH|O_NOFOLLOW)` on ENOSYS, which tawcroot already handles. Reproduce: `flatpak --user install flathub org.gnome.Calculator` in a guest under tawcroot: `Failed to install org.gnome.Platform: Failed to open metadata: followed too many symlinks`.
- **How tested:** `ARCH=aarch64 scripts/build-tawcroot.sh` builds. Phone: `flatpak --user install -y --noninteractive flathub org.gnome.Calculator` installs, `flatpak --user info org.gnome.Calculator` exits 0 (needs a reachable system D-Bus for the parental-controls check; see T462 notes).
- **Upstreamable:** yes, generic: any untrapped path-taking syscall escapes the guest view; ENOSYS is the established fallback pattern here and glibc/libglnx handle it.

## 0010-tawcroot-token-resolve-in-ro-binds-and-bind-caps.patch (pin a49a407)

- **What changed:** `path_orchestrate.c` (`bind_token_rebase`), `path.c` (`prod_readlink_bind`), `path_oracle.h` (`readlink_bind`): for a path routed into a READ-ONLY bind, run the token-aware symlink resolver rooted at the bind src fd. Only a `tawcroot:link:N` hit changes the result (rebased onto the link store); otherwise the plain bind route is kept. Also `TAWCROOT_MAX_BINDS` 32->48, `TAWCROOT_EXEC_STATE_MAX_BINDS` 16->48 (exec state version 9), `TAWCROOT_MAX_RESERVED_FDS` 64->96.
- **Why:** the orchestrator skips the symlink resolver for bind-routed paths, so emulated hardlinks (token symlinks) inside a bind src were unresolvable: an ostree/flatpak runtime bound as `/usr` fails (`/usr/bin/env` -> exit 60 in the loader). Separately, only the first 16 binds were ferried across exec, silently dropping later binds in child processes (flatpak sandboxes use 25+). Reproduce: `tawcroot -r ROOT -b <flatpak runtime files>:/usr:ro -- /usr/bin/env true`.
- **How tested:** phone: `flatpak run --command=sh org.gnome.Calculator -c ...` and Bazaar start through the T462 spawner (scripts/phone-flatpak-test.sh: FLATPAK_RUN_OK=1, BAZAAR_RUN_OK=1). Unit-test mocks have no `readlink_bind`, so they are unaffected (not run).
- **12-21 update:** token resolution now applies to read-write binds too. Bazaar binds the flatpak user repo rw into its sandbox; its ostree objects are tokens, so checkout failed `Opening content object ...: openat: No such file or directory` for every install. Verified on phone: Bazaar-bundled flatpak installs org.freedesktop.Platform 26.08. Host tests: 2808 pass, 1 known failure (`exec_child_runs_guest_when_orphaned_to_init`).
- **12-21 update 2:** an ABSOLUTE symlink inside a read-only bind is a guest path: the bind walk stops there (`oracle.abs_restart`, `path_resolve.c`) and translation restarts from the guest root. Before, the kernel followed it on the host -> ENOENT (flatpak `/app/bin/zypak-wrapper -> /app/bin/zypak-wrapper.sh`: Heroic "zypak-wrapper: command not found"; runtime `/usr/share/X11/xkb -> /usr/share/xkeyboard-config-2`: Zen XKB assertion). Limited to ro binds: rw binds include /proc, whose magic links are host paths. Test `linkstore_bind_abs_symlink_is_guest_path` (in 0011). Host tests: 2809 pass, 1 known failure.
- **Upstreamable:** partly. The caps and exec ferry fix: yes. Token resolution in binds: LodOS-specific.

## 0011-tawcroot-bind-link-fallback-copies.patch (pin a49a407)

- **What changed:** `src/syscalls_link.c`: when either `linkat` operand is on a bind (both the path and the `AT_EMPTY_PATH` form), the emulation now makes an independent copy at the new name (`O_EXCL`, so `EEXIST` stays; mode copied; symlink sources copied as symlinks; `copy_file_range` then `sendfile`). The v1 move-and-symlink-back is kept only for the no-store case. `include/sysnr.h`: `sendfile`, `copy_file_range` numbers.
- **Why:** v1 moved the source to the new name and left a symlink at the old one. Right for the publish idiom (`link(tmp, final); unlink(tmp)`), wrong for the checkout idiom: ostree/flatpak does `link(repo_object, tmpdir/file)` and later removes the tmp dir, so the repo object became a dangling symlink. That broke flatpak appstream (`appstream.xml` dangling) and made Bazaar crash on start (T678).
- **How tested:** `LC_ALL=C tawcroot/test.sh --host`: all link/linkstore tests pass; `linkstore_bind_dst_link_copies` (replaces the v1 bind test) checks the source stays a regular file after the new name is removed, and EEXIST; `linkstore_bind_operands_degrade` also asserts the source stays regular. Unrelated pre-existing failure: `exec_child_runs_guest_when_orphaned_to_init`.
- **Upstreamable:** yes (generic; upstream hits it with any bind + hardlink checkout). Trade-off: names on binds no longer share an inode.

## 0012-tawcroot-other-process-root-link-is-guest-root.patch (pin a49a407)

- **What changed:** `include/proc_shadow.h`, `src/proc_shadow.c`: `/proc/<other pid>/root` gets its own class (`TAWCROOT_PROC_MAGIC_ROOT_OTHER`). `src/path.c`: when that link reads `/` (the process has the same kernel root as we do, true for every guest process because tawcroot never chroots), traversal is rewritten to the guest root, as already done for our own root link. Otherwise it stays contained as before. The bare link still reads `/`.
- **Why:** xdg-desktop-portal opens `/proc/<caller pid>/root` for every request to tell sandboxed callers apart. The old containment refused it (host `/` is not in the guest view), so every portal call failed with `Portal operation not allowed: Unable to open /proc/<pid>/root`: no dark-mode setting, file chooser or secret storage through portals. Reproduce: in the guest, `sleep 9 & ls /proc/$!/root/etc` fails without the patch.
- **How tested:** `LC_ALL=C tawcroot/test.sh --host`: 2809 pass, 1 known failure (`exec_child_runs_guest_when_orphaned_to_init`). `hosted_proc_other_pid_root_routes_to_guest_root` checks that guest paths resolve, that a host file outside the view still misses, and that a dead pid misses. `scripts/pc-session-services-test.sh` (portal, keyring and sound under tawcroot): PASS. Not yet run on the phone.
- **Upstreamable:** yes, generic: a real chroot gives the same answer. Side effect: naming the rootfs by its host path through another process's root link no longer works.

## 0013-tawcroot-named-cpuinfo-from-rootfs.patch (pin a49a407)

- **What changed:** a read-only open of `/proc/cpuinfo` gets `<rootfs>/var/lib/lodos/cpuinfo` when that file exists; otherwise the real file, as before. Metadata calls still answer for the real file.
- **Why:** ARM64 kernels write no `model name`, so Settings > About showed an empty processor line. The app writes the copy at session start (`SystemIdentity.kt`): the real text plus a `model name` line per core.
- **Limit:** the copy is from session start; cores that go offline later stay listed.
- **Upstreamable:** no, the path is a LodOS choice.
