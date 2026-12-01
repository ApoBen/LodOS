# Live display rotation design (T293)

VERDICT: NOT YET. Keep the T292 orientation lock. Live rotation needs a Wayland output-mode change end to end (host, nested phoc, AHB slot realloc, Activity resize). Do it as the 6 steps in section 3, after the zero-copy path (T273) is verified. Pure research, nothing implemented.

## 0. Current state (from code)

- `DisplayActivity.kt:102-105` (T292): phone pins portrait, tablet locks start orientation. The guest output size is fixed at session start.
- `CompositorIni.kt:27` writes `[output:WL-1] mode=WxH scale=S` into phoc.ini once. A rotate changes W/H, so the ini is stale.
- `native/lodos-wl/src/lib.rs:474,1048`: `output_size` is set once at server start. `new_toplevel` (lib.rs:929) and the other configure sites (968, 983) send this fixed size to clients.
- `native/lodos-wl/src/ahb_pool.rs:297` `alloc_slot(w,h,format,usage)`: slots are allocated for one size. A new size means new AHBs.
- `AndroidManifest.xml:45,51`: `configChanges` already includes `orientation|screenSize|smallestScreenSize`, so the Activity is not recreated on rotate. The surface gets a resize callback only.

## 1. REUSE SCAN

Method: `gh search repos` (metadata only, 2026-12-02). Source for the top hits was NOT read this pass, so no rotation code was verified there. Next step is to read the relevant files before reusing any of them.

Repos checked:
- `adittaya/labwc-android` (Wayland desktop on Android via Termux): found. Rotation/resize handling not inspected.
- `termux/termux-x11` (Android X server): found in search. Its resize-on-rotate path is the closest Android-side precedent (it sends a new X screen size on surface change). Not read yet.
- `brunodev85/winlator`, `Morris118/winlator-framegen`: found. Winlator renders through its own XServer and resizes its view on config change. Not read yet.
- `tawc` (our own `patches/tawc`): no rotation code.
- `tawc wayland android` search: no hits.
- Upstream wlroots and phoc (pinned in `patches/wlroots`, `THIRD_PARTY.md:40`): wlroots 0.18 has `wlr_output_management_v1` and `wlr_output_set_custom_mode`. Phoc exposes `transform` in its config. Both need a check against the pinned tree, not assumed.

Decision: reuse the upstream protocols (`wl_output`, `zxdg_output_manager_v1`, `wlr-output-management`). Do not write a new protocol. Adopt the termux-x11 resize approach only after reading it.

## 2. Required changes (by layer)

a. Wayland host (`native/lodos-wl`):
- Add an output-size update API: `set_output_size(w,h)`. It must send `wl_output.mode` + `done` and `zxdg_output_v1.logical_size`, then re-send `xdg_toplevel.configure` to all toplevels (currently sent only in `new_toplevel`, lib.rs:929).
- Add `wlr-output-management` (or accept phoc's own `wlr_output` change) so nested phoc sees a mode change.

b. Nested phoc (`patches/wlroots`, phoc config):
- Either re-write phoc.ini and restart phoc (simple, drops the session), or send a mode change through output-management (keeps apps, needs a patch to wlroots if the wayland backend does not allow it).
- `transform=90|270` in phoc.ini is the other option for landscape-only content. Verify that phoc 0.46 honors it on the wayland backend.

c. DisplayActivity (`DisplayActivity.kt`):
- Remove the T292 lock for tablets (and phones if wanted). Keep `configChanges` as is.
- On `onConfigurationChanged` / surface size change, call the session controller with the new size (debounced, one event per rotation).

d. Zero-copy AHB path (`ahb_pool.rs`, T273):
- On size change, drain in-flight slots (wait for release), free the old pool, and `alloc_slot` a new pool at the new size. Re-send the dmabuf/AHB import to the client.
- Frames presented during the switch must be dropped, not stretched.

e. Session/config glue (`GuestSessionService.kt`, `CompositorIni.kt`):
- Pass the real size on every change, not only at start. Keep CompositorIni as the single formatter.

## 3. Step list (each <= 1 small task)

1. Read termux-x11 and labwc-android rotate/resize code; write the result in section 1. Files: this doc only. (research, PC)
2. Add `set_output_size` to lodos-wl: update mode, xdg_output, re-configure toplevels. Files: `native/lodos-wl/src/lib.rs`. Unit test on the headless backend.
3. Verify phoc reacts to an output mode change on the wayland backend (or pick the transform route). Files: `patches/wlroots/`, `patches/` README. Patch only if needed.
4. AHB pool realloc on size change with drain. Files: `native/lodos-wl/src/ahb_pool.rs`. Test with the existing fake allocator (ahb_pool.rs:807).
5. DisplayActivity: drop the lock, forward size changes (debounced). Files: `DisplayActivity.kt`, `GuestSessionService.kt`, `CompositorIni.kt`. JVM test for CompositorIni + debounce.
6. Device check on tablet and phone (rotate with a running phosh desktop, no garbled edges, touch maps correctly). Files: screenshot in `docs/screens/`. Needs device.

## 4. Risks

- Rotating during a frame: old-size frames presented on new-size output (garbled edges). Step 4 must drop them.
- Restarting phoc (option b1) kills open apps. Acceptable only as a first cut.
- Touch coordinates: `input_map.rs` already handles rotation for touch, but its output size must update too.
- Upstream: the output-mode change in wlroots may be a generally useful patch. Mark it `upstreamable: yes/no` in `patches/wlroots/README.md` when written.

## 5. Not checked

- Source of the GitHub hits above (only metadata read).
- Whether phoc 0.46 accepts a mode change at runtime.
- Real-device behavior. Nothing was run on a phone or tablet.
