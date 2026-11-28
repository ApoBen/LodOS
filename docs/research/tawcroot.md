# T176: tawcroot vs proot on PC x86_64 (D4 alternative)

Scope: PC (x86_64 host) only. No phone, no GUI. Script: `scripts/tawcroot-spike.sh`. Rootfs `build/pc-rootfs` used read-only.

## Setup
- Source: `https://github.com/wmww/tawc.git` @ `a49a4075228f4801dadc1eee584aed33fe8ea4ce` (same pin as T172), cloned to `third_party/src/tawc` (gitignored).
- Build: `make -C third_party/src/tawc/tawcroot tawcroot` (host `cc`, `-static -nostdlib`, freestanding, `--image-base=0x10000000`). Output `third_party/src/tawc/build/tawcroot-host/tawcroot` (197 KB). Builds clean with `-Werror`.
- proot: `build/proot/x86_64/proot` (termux/proot `c0b2d098`, same as `scripts/pc-guest.sh`).
- Flags tawcroot: `-r ROOTFS -b /dev:/dev -b /proc:/proc -b /sys:/sys -- env -i ...`.
- Flags proot: `-0 -r ROOTFS --link2symlink --sysvipc --kill-on-exit -b /dev -b /proc -b /sys -w /root env -i ...`.
- Deviation: the launcher's `/dev/shm` and `/run/host-xdg` binds are left out for both backends. Those targets do not exist in `build/pc-rootfs`, and proot would create them, which would write into the rootfs. Otherwise the flags match.

## Results

| check | tawcroot | proot | note |
|---|---|---|---|
| `apt-get --version` | OK (apt 3.0.4) | OK | |
| `dpkg -l \| wc -l` | OK (781) | OK (781) | |
| `python3 -c 'import ssl'` | OK (OpenSSL 3.5.7) | OK | |
| `ls /proc/self/fd` | OK | OK | needs `-b /proc` |
| `pwd` (inherited cwd) | **FAIL** before T179: `getcwd() failed: No such file or directory`. **OK after T179 patch** (`/`) | OK (`/root`) | see gap 1, `patches/tawc/0001-*` |
| `bash` fork+exec x200 | OK (warning on stderr, rc 0) | OK | |
| `/bin/true` x200, median of 5 runs | **~274 ms** (range 257-362) | **~505 ms** (range 472-599) | ~1.8x faster; the loop also execs `env -i`, so both numbers include that exec |

Raw: `TAWCROOT_OK` / `PROOT_OK` / `TIME` lines from `scripts/tawcroot-spike.sh`.

## Syscall and behaviour gaps hit
1. **getcwd after chroot (blocking for shells; FIXED by `patches/tawc/0001-*`, T179).** tawcroot does not remap the process cwd when it enters the new root. The host cwd (`/`, or any host path) stays in the process, so `getcwd()` returns ENOENT. Shells print `getcwd() failed` at startup and `pwd` fails. Python `os.getcwd()` raises `FileNotFoundError`. Commands still exit 0 and `apt`/`dpkg`/`python` work, but this would surface in every login shell. Fix (T179): the launcher chdirs to the rootfs before the guest starts when its cwd is outside the view. Spike rerun: `TAWCROOT_OK pwd => /`, no getcwd error in any `TAWCROOT_` line.
2. Bind-mount targets are required. Without `-b /proc:/proc` the `/proc/self/fd` probe fails.
3. Not tested here: `/dev/shm`, Unix sockets to a Wayland display, `io_uring`/`memfd`/`pidfd`/`userfaultfd`, glibc signal-heavy code (Mesa, box64, Wine), and any GUI. These are the risks for phosh.

## License (files we would ship)
- `LICENSE` (repo root), project license: GPL-3.0.
- `LICENSE.MIT`: MIT, copyright 2026 Sophie Winter. README "Licensing": all code outside `deps/` is MIT. `tawcroot/` has no per-file SPDX headers, so it takes the MIT grant.
- Ship only `tawcroot/` (MIT). Its MIT code is GPL-3 compatible. `deps/` (GPL-3 termux-shared widget) is not needed.
- Recorded in `THIRD_PARTY.md`.

## Verdict: **spike-on-phone (not adopt, not reject)**
- Works on PC for the apt, dpkg, python and /proc path. Speed: 5 runs gave a median of ~1.8x faster than proot on the exec loop, but the acceptance run gave 563 vs 480 ms, so the advantage is not reliable on this host yet. Upstream stat/open micro-benchmarks were not re-measured here.
- Blocker before any adoption: gap 1 (getcwd). Fix it or patch it before a guest session can rely on tawcroot.
- Keep proot as default (D4). The phone spike needs an arm64 build of tawcroot (not built here), the Android phantom-process killer (tawc README, R6 in ai.md), and Mali/Phosh smoke tests. None of that is done.
- Next steps: (a) ~~patch getcwd~~ done in T179 (`patches/tawc/0001-*`, candidate upstream; test still open: no handler test yet); (b) build arm64 via `tawcroot/build.sh`; (c) phone spike: phosh start + `apt-get --version` under tawcroot vs proot.
