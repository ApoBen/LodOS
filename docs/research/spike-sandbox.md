# spike-sandbox — isolated runner for PC guest spikes (R78)

`scripts/spike-sandbox.sh` runs a command inside a throwaway copy of the PC guest
rootfs under [bubblewrap](https://github.com/containers/bubblewrap) (bwrap, ~30 lines
here). It exists because proot has no PID namespace: a guest `systemd`/`pkill`/`kill -9 -1`
could signal host processes (T276 killed the host desktop twice). In this sandbox
the guest only sees its own PIDs and mounts.

## Usage

```sh
scripts/spike-sandbox.sh --make systemd        # build/spike-rootfs-systemd (cp -a --reflink=auto)
scripts/spike-sandbox.sh build/spike-rootfs-systemd /bin/sh
scripts/spike-sandbox.sh build/spike-rootfs-systemd systemd --system --unit=multi-user.target
```

`--make <name>` copies `build/pc-rootfs` to `build/spike-rootfs-<name>` (reflink
when the filesystem allows) if absent, and prints the path. The runner refuses to
run guest code directly from `build/pc-rootfs`; always use a named copy so a spike
cannot corrupt the shared base rootfs (and repeated spikes start from the same state).

## What is isolated

- **PID**: private PID namespace (`--unshare-pid`). Inside, `ps -e` shows only the
  sandbox's own processes; `kill -9 -1` only affects the sandbox. bwrap is PID 1 of
  the namespace and reaps the children.
- **Mount**: private mount namespace. The only host filesystem visible is the given
  rootfs, bound rw at `/`. `/proc` and `/dev` are fresh, `/run` and `/tmp` are empty
  tmpfs, so host `/run/user/*` sockets and the user D-Bus bus are absent.
- **IPC/UTS/cgroup**: private IPC namespace, hostname `lodos-spike`, cgroup namespace
  attempted (`--unshare-cgroup-try`).
- **Environment**: `--clearenv`; only `HOME=/root`, `PATH`, `TERM`, `LANG` are set.
  No `DBUS_SESSION_BUS_ADDRESS`, `XDG_RUNTIME_DIR` or other host vars leak in.
- **Lifetime**: `--die-with-parent`, so a killed runner takes the whole spike with it.

## What is not isolated

- **Network is shared** with the host (no `--unshare-net`), so spikes can install
  packages / reach the network as usual.
- **No GPU**: no `/dev/dri`, no host `/sys`, no Wayland/X socket. This runner is for
  init/package/service spikes, not for graphics bring-up (use `scripts/pc-guest.sh`
  for that).
- The rootfs copy is writable and **persists** between runs; delete
  `build/spike-rootfs-<name>` for a clean slate.
- Kernel is shared: guest code still runs on the host kernel, and a kernel bug is not
  contained.
