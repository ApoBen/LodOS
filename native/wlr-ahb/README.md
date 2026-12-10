# native/wlr-ahb — wlroots AHB-WSI allocator (lodos_ahb)

## What
A `wlr_allocator` implementation (`lodos_ahb.c` / `lodos_ahb.h`) for wlroots 0.18.
`wlr_lodos_ahb_allocator_create()` allocates a fixed 3-slot swapchain per nested
Wayland output; slots are host-allocated AHB/dmabuf objects fetched over the
`$LODOS_AHB_WSI_SOCK` socket through the reused ICD AHB WSI client in
`native/vk-bridge/icd/` (`wsi_ahb_swap.c`, `ahb_wsi_select.c`, `ahb_wsi_client.c`,
`ahb_wsi_proto.c`). `lodos_ahb_buffer_present()` sends `OP_PRESENT` to the host with
an optional native acquire-fence fd (`SCM_RIGHTS`); if the host has no slots the
allocator returns NULL and logs `LODOS_WLR_AHB fallback`. Files: `lodos_ahb.c`,
`lodos_ahb.h`, `test_lodos_ahb.c`, `test_lodos_ahb_render.c`.

## Why
With `LODOS_WLR_AHB=1` the nested `phoc` (wlroots backend) should render straight
into host AHB slots and let SurfaceFlinger scan them out zero-copy, instead of
`glReadPixels` into `wl_shm`. Design and upstream study:
`docs/design/wlr-ahb-target.md`; the protocol side is
`docs/design/wsi-ahb-export.md`. The SHM readback path stays the default and the
automatic fallback when `LODOS_WLR_AHB` is unset or 0.

## Build
Not built standalone. `scripts/wlr-ahb-inject.sh <wlroots-src>` copies
`lodos_ahb.{c,h}` plus the four `native/vk-bridge/icd/` WSI client files into
`render/lodos_ahb/` of a work copy and appends a `wlr_files` block to
`render/meson.build` (see `patches/wlroots/README.md`, section "lodos_ahb
allocator"). The PC, phone and tablet wlroots build scripts
(`scripts/pc-build-wlroots-nodrm-guest.sh`, `scripts/phone-wlroots-build.sh`,
`scripts/tablet-wlroots-build.sh`) call the injector on their work copy — never
on the pristine `build/wlroots-src`. Present-side hookup is
`patches/wlroots/0003-lodos-ahb-zero-copy-present.patch`.

## Test
Two suites, both compiled with `cc -std=c11 -Wall -Wextra -Werror
-D_GNU_SOURCE -DWLR_USE_UNSTABLE -pthread` against the wlroots headers in
`build/wlroots-src/include` / `build/wlroots-nodrm/include` (see the exact
commands in `orch/accept/T265.sh` and `orch/accept/T268.sh`):
- `test_lodos_ahb.c`: in-process mock host over AF_UNIX; checks DMABUF, LIMIT,
  PRESENT_RELEASE, FREE, FALLBACK markers and ends with `LODOS_AHB_TESTS OK n`.
  No GPU needed.
- `test_lodos_ahb_render.c`: needs a real GPU (`/dev/dri/renderD128`); renders
  into a udmabuf-wrapped slot memfd via GLES2 and expects
  `ZERO_COPY_RENDER_OK px=255,0,0,255`. Software GL is rejected, not a fallback.
- End-to-end: `scripts/pc-phoc-ahb.sh on|off <outdir>` (PC guest phoc),
  `scripts/phone-phoc-ahb.sh on|off` (phone phoc + lodOS-wl) and
  `scripts/phone-gpu-client.sh` (phone phoc + glmark2, AHB on by default on
  real GPU) all switch the AHB present path with `LODOS_WLR_AHB=1|0`.

## Used by
`phoc` (nested Wayland output) via the injected wlroots library: the 0003 patch
creates the swapchain on this allocator when `LODOS_WLR_AHB=1`, presents with
`lodos_ahb_buffer_present()` and holds up to 2 slot buffers (`lodos_ahb_held[2]`)
for 3-slot rotation. Runs in the PC guest
(`scripts/pc-build-wlroots-nodrm-guest.sh`), on the phone
(`scripts/phone-gpu-client.sh`) and on the tablet
(`scripts/tablet-wlroots-build.sh`). The host side slot pool is
`native/lodos-wl` (`ahb_pool.rs` / `ahb_server.rs`, per
`docs/design/wlr-ahb-target.md`). No android/app code references `lodos_ahb`
directly — only the injected wlroots build does.