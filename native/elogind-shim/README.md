# elogind-shim

## What

`native/elogind-shim/elogind_shim.c` is an `LD_PRELOAD` shim for running Debian's `elogind`
rootless inside the LodOS guest (guest glibc, aarch64). It is header-free C
(`-nostdlib`) and overrides:

- `socket`: a failed `AF_NETLINK`/`NETLINK_KOBJECT_UEVENT` socket is replaced by an idle
  `AF_UNIX`/`SOCK_DGRAM` fd (pollable via epoll, never readable), with `bind`, `setsockopt`
  and `getsockname` stubbed for that fd so sd-device-monitor initialises.
- cgroup2: `statfs`/`statfs64`/`fstatfs`/`fstatfs64` report `CGROUP2_SUPER_MAGIC` for
  `/sys/fs/cgroup` paths; `mkdir`/`mkdirat` there create minimal `cgroup.*` files and
  `rmdir`/`unlinkat(AT_REMOVEDIR)` remove them before retrying.
- `mount`/`umount2` on `/run/user/*` return success when the kernel answers `EPERM`/`EACCES`.
- `open`/`open64`/`openat` synthesise `/proc/<pid>/cgroup` from the scope name recorded in
  `/run/systemd/lodos-session-scope`, and create the missing `/run/systemd/inhibit/*.ref`
  fifo. Setting `LODOS_SHIM_TRACE=1` prints failed `open*` paths (ENOENT) to stderr.

There are no unit tests in this directory.

## Why

Android's SELinux policy denies the netlink uevent socket and the cgroup2 mount is not
writable by the shell uid, so elogind (pulled in by phosh) fails or logs errors in the proot
guest. The shim papers over exactly those calls; it is a probe workaround, not a general
cgroup implementation (resource controllers stay unavailable). Background:
`docs/research/S3-phosh-guest.md` and `docs/ARCHITECTURE.md`.

## Build

Same command as `scripts/stage-jnilibs.sh` and `scripts/guest-init.sh`:

```
clang --target=aarch64-linux-gnu -O2 -Wall -fPIC -shared -nostdlib -fno-builtin -fuse-ld=lld \
  -o build/elogind-shim/libelogind_shim.so native/elogind-shim/elogind_shim.c
```

`scripts/stage-jnilibs.sh` adds `-Wl,-z,max-page-size=16384 -Wl,-z,common-page-size=16384`
and installs the result as `android/app/src/main/jniLibs/arm64-v8a/liblodos_elogind_shim.so`.
`clang` and the NDK come from `orch/env.sh` (`ANDROID_NDK`).

## Test

Unknown: verified only end-to-end through elogind, not by a dedicated test. `scripts/guest-init.sh`
pushes the shim, preloads it into `/usr/libexec/elogind`, then checks `org.freedesktop.login1`
on the system bus (`busctl` list, `gdbus` Peer.Ping) and runs `loginctl list-sessions`/`list-seats`.
`scripts/phone-phosh-session.sh` waits for `org.freedesktop.login1` the same way.

## Used by

- `LD_PRELOAD` of `/usr/libexec/elogind` in `scripts/guest-init.sh`,
  `scripts/phone-phosh-session.sh`, `scripts/phone-phosh-gpu.sh` and `scripts/phone-desktop.sh`
  (the last two chain it with `native/unix2abstract/unix2abstract.c`).
- `android/app/src/main/java/org/lodos/app/ProbeActivity.kt`: copies the packaged
  `liblodos_elogind_shim.so` to `usr/local/lib/lodos/libelogind_shim.so` and puts
  `LD_PRELOAD=/usr/local/lib/lodos/libelogind_shim.so` in its generated `elogind.service`.
- `scripts/stage-jnilibs.sh`, which stages it into the APK `jniLibs`.
- Not used by `native/lodos-init`; its builtin `elogind.service` starts `/usr/libexec/elogind`
  without the shim.
