<!-- Draft for wmww/tawc. Post with: gh issue create -R wmww/tawc --title "<TITLE below>" --body-file docs/upstream/tawc-issue.md  (NOT posted yet; user approves) -->
TITLE: tawcroot: guest getcwd() fails with ENOENT when launcher starts outside the rootfs

## Human description
<!-- USER: write 1-3 sentences in your own words here -->

## Repro
Tested on tawc main `c031f3d2092826aae9e15c62e41e51706386f7ed` (2026-12-01), host x86_64 Linux PC. Android arm64 not tested on this commit.

```sh
git clone https://github.com/wmww/tawc && cd tawc
git checkout c031f3d2092826aae9e15c62e41e51706386f7ed
LC_ALL=C make -C tawcroot tawcroot     # LC_ALL=C: the link check greps readelf's English "Type:" output
TAWCROOT=$PWD/build/tawcroot-host/tawcroot
ROOTFS=/path/to/debian-or-ubuntu-rootfs   # any rootfs directory
(cd / && "$TAWCROOT" -r "$ROOTFS" -- /bin/sh -c pwd)
```

## Expected / Actual
- Expected: `/` printed, exit 0, no errors.
- Actual: `sh: 0: getcwd() failed: No such file or directory`, `pwd` prints nothing, exit 0. Login shells print the same. `apt-get`, `dpkg` and Python `os.getcwd()` show the same error. Running the same command from a cwd inside the rootfs works.

## Proposed fix
Patch against main: `patches/tawc/0001-tawcroot-chdir-to-rootfs-when-cwd-outside-view-main.patch` (LodOS repo). In `prod_main`, after `tawcroot_rootfs_init()` and before `tawcroot_exec_handler_perform()`: if `tawcroot_cwd_to_guest_abs()` fails for the inherited cwd, raw-`chdir()` to `tawcroot_rootfs_host_path`. The chdir runs before the seccomp filter is installed. It is 13 lines in `tawcroot/src/main.c`. Verified: it applies cleanly to c031f3d, builds with `-Werror`, and `pwd` then prints `/`.

LLM disclosure: technical sections drafted by Claude Haiku 5.5 (LodOS runner), reviewed by Claude.
