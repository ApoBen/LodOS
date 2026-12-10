# t385bt

## What
`bt.c` is a single-file `LD_PRELOAD` shared object. Its constructor arms only in the
process that has `T385_BT_OUT` set (it then unsets the variable, so exec'd children stay
unarmed). A detached watcher thread sleeps `T385_BT_DELAY` seconds (default 20), then sends
`SIGUSR2` with `tgkill` to every thread in `/proc/self/task`; each thread's handler writes
`TID <tid>` plus `backtrace_symbols_fd()` output to that file. Output goes to fd 2 if
`T385_BT_OUT` cannot be opened.

## Why
Under proot, `ptrace`/gdb attach fails ("already traced by" proot), so a hung client cannot
be inspected from outside. Threads therefore unwind themselves. It was used to capture the
T385 glmark2 swapchain stall; see `docs/research/T385-hang.txt` and the "T385 hang capture"
section of `docs/research/phone-zero-copy.md`.

## Build
No script in the repo builds this file (`scripts/ci-native.sh` covers cargo crates and
vk-bridge only), and I found no install/push step for the resulting `.so`. The runners
expect it at the guest path `/usr/local/lib/lodos/libt385bt.so`; the exact build command
used originally is not recorded anywhere I could find. Build it as a plain shared object,
e.g. `gcc -shared -fPIC -O2 -o libt385bt.so bt.c`.

## Test
There is no automated test. To check by hand: run a client with
`LD_PRELOAD=libt385bt.so T385_BT_DELAY=2 T385_BT_OUT=/tmp/bt.txt`, and after the delay
`/tmp/bt.txt` should contain `TID` blocks; both runner hooks do exactly this.

## Used by
- `scripts/phone-app-zc.sh` (line 83): preloads it for the in-app glmark2 run, delay 2 s,
  output `/tmp/t390-glmark-bt.txt`.
- `scripts/phone-gpu-client.sh` (line 119): preloads it only for the `GPU` client, output
  `$T316_TMP/bt_GPU.txt`, default delay.
Both hooks are guarded by `[ -s /usr/local/lib/lodos/libt385bt.so ]`, so the runners work
without it. The Lua/LodOS GPL-3.0-or-later header is on line 1 of `native/t385bt/bt.c`.
