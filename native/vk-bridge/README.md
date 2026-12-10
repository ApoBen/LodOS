# vk-bridge

Guest-Vulkan-call bridge: a guest-side Vulkan ICD forwards calls over a
socket/memfd transport to a host-side server that calls the real Android
Vulkan driver.

## What

- `native/vk-bridge/gen/gen.py` reads Khronos `vk.xml` plus a command list
  (`native/vk-bridge/gen/cmds.txt`, `cmds_icd.txt`, `cmds_e2e.txt`) and emits
  C marshalers and the RPC layer (`rpcgen.py`).
- `native/vk-bridge/transport/ring.c` and `sock.c`: `memfd` SPSC rings plus an
  `AF_UNIX` socket carrying `SCM_RIGHTS` fds.
- `native/vk-bridge/server/vkb_server.c`: `dlopen`s the system `libvulkan.so`,
  replays requests, keeps real allocations mapped, copies mapped bytes.
- `native/vk-bridge/client/vkbc.c` (plain C client API) and
  `native/vk-bridge/icd/icd.c` (Vulkan ICD over that client, WSI in
  `native/vk-bridge/icd/wsi_wayland.c` + `ahb_wsi_*`/`wsi_ahb_swap.c`).
- Generated sources go to `build/vk-bridge/` and are not in the repo.

## Why

A glibc guest cannot load the bionic Android Vulkan driver in-process; the
socket bridge is the IPC fallback when a direct guest driver (Turnip,
PanVK-kbase) is unavailable. Mapped memory uses a client `memfd` shadow copy
shipped with `SCM_RIGHTS`, so no process pointers cross the glibc/bionic
boundary. It is copy-based compatibility, not zero-copy Mali import. See
`native/vk-bridge/NOTES.md` for limits (WSI, batching, Zink coverage) and
`docs/ARCHITECTURE.md` for where the fallback sits.

## Build

Codegen needs `python3` and a Vulkan-Headers checkout (cloned by the scripts
into gitignored `third_party/src`).

- `native/vk-bridge/build-host.sh` - codegen + gcc roundtrip test, host only.
- `native/vk-bridge/build-transport.sh` - builds and runs the transport test on
  host and on an Android device (`SERIAL`/`ANDROID_SERIAL`).
- `native/vk-bridge/build-e2e.sh` - full server+client e2e: NDK r30 aarch64
  build, `adb push`, run on device; `HOST=1` also builds and runs host
  binaries.
- Guest ICD (`libvulkan_lodos.so`) builds inside the proot guest; see
  `scripts/guest-vkicd-test.sh`.

## Test

- Codegen units: `python3 -I native/vk-bridge/gen/test_gen.py` and
  `python3 -I native/vk-bridge/gen/test_rpcgen.py`.
- `native/vk-bridge/test/desc_template_test.sh` (needs Vulkan-Headers) is the
  lane wired into `scripts/ci-native.sh`.
- Host fixtures through `libvulkan_lodos.so` -> bridge -> host ICD:
  `native/vk-bridge/test/host_triangle.sh`, `host_compute.sh`,
  `host_mapsync.sh`, `host_syncfd.sh`, `host_wsi.sh`, `host_zink.sh`.
- Phone/guest runs: `scripts/guest-vkbridge-test.sh` (glibc client <->
  bionic server), `scripts/guest-vkicd-test.sh` (vulkaninfo via the ICD),
  `scripts/pc-glesprobe-guest.sh`; `native/vk-bridge/tests/` holds the AHB WSI
  unit tests.
- Not verified here: Zink/vkcube are still incomplete (see NOTES.md).

## Used by

- `scripts/guest-vkbridge-test.sh`, `scripts/guest-vkicd-test.sh`,
  `scripts/guest-vkwork-test.sh` - guest ICD over the bridge.
- `scripts/pc-glesprobe-guest.sh` - host-side GLES probe through the bridge.
- `scripts/wlr-ahb-inject.sh` (and `scripts/phone-wlroots-build.sh`,
  `scripts/tablet-wlroots-build.sh`) - copies `native/vk-bridge/icd` AHB WSI
  sources into wlroots.
- `scripts/phone-vkwrap-spike.sh`, `scripts/phone-venus-spike.sh` - bridge
  spikes on device.
- `scripts/ci-native.sh` - runs the desc-template test.
