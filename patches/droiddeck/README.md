# DroidDeck bwrap shim

Upstream: https://github.com/Droid-Deck/DroidDeck
Pinned commit: `8cf1e60cc2672782c2f85f9bc6bbf0e7d4d89946` (GPL-3.0).
Vendored source: `native/flatpak-bwrap/droiddeck-bwrap`.

## 0001-lodos-unix-socket-spawner.patch

- What changed: retain DroidDeck's bwrap argument parser and replace its launcher-specific abstract socket framing with a path Unix socket request. The client sends parsed argv/environment/operations plus stdin, stdout and stderr through `SCM_RIGHTS`; it reads a four-byte exit status.
- Why: the guest runs under proot, so starting a nested proot there hangs when commands fork. A host process starts a sibling proot and keeps the guest-side shim as a forwarding client.
- Tested: `scripts/flatpak-spawner-selftest.sh` sends `echo`, verifies `/bin/false` returns 1, and completes 20 sequential requests.
- Upstreamable: no; the socket contract and sibling-rootfs resolution are LodOS-specific and require the LodOS host runner.

## 0002-flatpak-status-and-socket-config.patch

- What changed: read the path socket from `/etc/lodos/bwrap-spawner.sock` when Flatpak does not preserve the socket environment variable; report JSON child PID and exit status; include the failed socket stage in diagnostics.
- Why: Flatpak strips the runner-specific environment from some bwrap invocations, and it cannot allocate an instance ID without the JSON child status.
- Tested: `scripts/flatpak-run-test.sh` installs `org.freedesktop.Platform//24.08` and runs a shell command through the sibling-proot spawner; it prints `LODOS_FP_OK` and exits successfully.
- Upstreamable: no; socket configuration and status handling are LodOS-specific to the path-socket spawner.
