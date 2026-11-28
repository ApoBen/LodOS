# tawcroot (wmww/tawc) LodOS patches

Upstream: https://github.com/wmww/tawc (tawcroot/ subdirectory)
Pinned commit: `a49a4075228f4801dadc1eee584aed33fe8ea4ce`.

## 0001-tawcroot-chdir-to-rootfs-when-cwd-outside-view.patch

- **What changed:** `tawcroot/src/main.c` (`prod_main`). After the rootfs and binds are set up and before the guest is loaded, the launcher checks whether its inherited host cwd maps into the guest view (`tawcroot_cwd_to_guest_abs`). If it does not, it calls a raw `chdir()` to the canonical rootfs path, so the guest starts in `/`. A cwd that already maps into the view is kept. The chdir runs before the seccomp filter is installed, so it is not trapped.
- **Why:** tawcroot does not change the kernel cwd on guest entry. A launcher started from a host path outside the rootfs (for example `/`) gives a guest whose `getcwd()` returns ENOENT. Login shells then print `getcwd() failed: No such file or directory`, and `pwd` and Python `os.getcwd()` fail. Reproduce: `(cd / && tawcroot -r ROOTFS -- /bin/sh -c pwd)` before the patch prints the error.
- **How tested:** `scripts/tawcroot-spike.sh` on PC x86_64 with `build/pc-rootfs`. Before the patch: `TAWCROOT_FAIL pwd` (getcwd ENOENT). After: `TAWCROOT_OK pwd => /`. apt-get, dpkg, python3 ssl, `/proc/self/fd` and the fork/exec loop still pass. The patch was also verified on a clean pin: revert, let the spike apply it, rebuild with `make -C tawcroot tawcroot` (`-Werror` clean), run again.
- **Upstreamable:** yes. It is a generic fix for guests started with a cwd outside the root, and it does not depend on LodOS. It is a 13-line change. Before submitting upstream, check the tawc CONTRIBUTING rules and the project's test layout (`tawcroot/test.sh`), and add a handler or integration test if upstream requires one.
