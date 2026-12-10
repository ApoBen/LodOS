# tools/segv-bt

## What
`segvbt.c` is a small C source file (GPL-3.0-or-later) compiled into a shared
library that installs `SIGSEGV`/`SIGABRT` handlers via `sigaction` (constructor,
`SA_SIGINFO | SA_RESETHAND`). On a crash it writes the signal number, fault
address and up to 128 backtrace frames to `/tmp/lodos-gpu/t091-bt.txt`, each
frame resolved with `dladdr()` as `#N <addr> in <sym|??> (<dso>+0xOFF)`, then
re-raises the signal so the process dies with its original disposition.

## Why
The nested phoc compositor run by `scripts/pc-phoc-gles.sh` (wlroots/nodrm +
Mesa Zink in the pc-guest) crashed on startup without any diagnostics. This
probe is LD_PRELOADed into the guest so the crash stack is captured to a file
that survives the process death; the caller then uses the named frame to find
the faulting code instead of guessing.

## Build
Built on demand by `scripts/pc-phoc-gles.sh` when `PHOC_BT=1` is set:

    gcc -shared -fPIC -O2 -Wall -Wextra -o "$OUT/t091-segvbt.so" tools/segv-bt/segvbt.c -ldl

Only libc/libdl are used, so plain guest-compatible flags suffice. The `.so`
and the output directory are bind-mounted into the guest at
`/tmp/lodos-gpu/` and preloaded via `LD_PRELOAD=/tmp/lodos-gpu/t091-segvbt.so`.

## Test
End-to-end via `scripts/pc-phoc-gles.sh` with `PHOC_BT=1`; the crash capture is
checked by `orch/accept/T111.sh` against `build/pc-guest-gpu/t091-bt.txt`. If
phoc does not crash, the script writes a single `NO_CRASH` line to the same
file. Per `orch/tasks/T111.md` NOTES, a forced host SIGSEGV produced 13 frames
(rc=139).

## Used by
- `scripts/pc-phoc-gles.sh` (opt-in `PHOC_BT=1` build + LD_PRELOAD).
- `orch/accept/T111.sh` (reads the captured backtrace file).
- `orch/tasks/T111.md` (origin/usage notes); see also `orch/tasks/T097.md`.
- Listed as a developer probe in `docs/ARCHITECTURE.md` and license-audited in
  `docs/LICENSE-AUDIT.md`.