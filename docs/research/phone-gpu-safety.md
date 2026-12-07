# T453: Phone GPU Safety & SurfaceFlinger Coexistence A/B Study

## Problem Summary

Running the zero-copy Wayland desktop (`phoc` over `panvk-kbase`) alongside GPU-accelerated Linux apps (`krita`, `glmark2-es2-wayland`, `gtk4-demo`, `vkcube` via Zink/PanVK) caused two failure modes on the Mali-G720 phone:

1. **SystemUI / `system_server` ANRs & phone freeze**: Android `screencap` timed out (10 s) or returned 0-byte PNGs and `dumpsys dropbox` recorded `system_server_anr` / `system_app_anr` because SurfaceFlinger stalled behind contended PanVK-kbase work and unsignaled KCPU `sync_file` acquire fences.
2. **Compositor starvation & black screen**: `phoc` dropped to `1 frame / 12.29 s` (up to `18.4 s`), hit `timeout on subqueue 0 -> DEVICE_LOST`, and crashed (`SIGSEGV`/`SIGKILL`), while `lodos-init` left `lodos-phoc.service` / `lodos-phosh.service` dead without restarting them.

## A/B Matrix (`scripts/phone-gpu-safety.sh` & `scripts/phone-app-zc.sh`)

All concurrency tests ran `krita --nosplash --new-image` + `glmark2-es2-wayland --fullscreen` loop + `vkcube --wsi wayland` + `gtk4-demo --run=listview_colors` concurrently under `phoc` zero-copy, timing `adb exec-out screencap -p` every 2 s (aborting early after two >5 s / failed screencaps).

| Variant | Driver / Patches | Group Priority (`LODOS_KBASE_GROUP_PRIO`) | `0008` KCPU `sync_file` | Result (`phone-gpu-safety.sh`) | `SCREENCAP_MAX_MS` | `SCREENCAP_FAIL` | `SYS_ANR` | `FPS_APP` (`phone-app-zc.sh`) | Notes |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| **A (baseline)** | `0001-0013` (`6e8169c8...`) | `HIGH` (0) all | ON (all) | **FAIL** (aborted at `78 s`) | `3920` (plus `6x` >10s timeouts) | `6` | `0` | `131-145` | `phoc` stalled `12.29 s/frame`; `glmark2` blur dropped to `1 FPS (12256 ms)` |
| **B1** | `0001-0014` (`6d581fcd...`) | `LOW` (2) all | ON (all) | **FAIL** (`90 s` run) | `4391` (plus `5x` >10s timeouts) | `5` | `0` | `97` | `phoc` still stalled `12.29 s/frame` -> `timeout on subqueue 0 -> GL_CONTEXT_LOST`; `glmark2` blur `1 FPS (6115 ms)` |
| **B2** | `0001-0015` (`a38109a2...`) | `MEDIUM` (1) all | ON (all) | **FAIL** (aborted at `24 s`) | `8292` (plus `1x` >10s timeout) | `1` | `0` | — | `t=6s` screencap timed out (`10005 ms`), `t=16s` `8292 ms` |
| **C1** | `0001-0007, 0014` (`e255f13c...`, no `0008-0013`) | `LOW` (2) all | OFF | `91 s` PASS | `720` | `0` | `0` | `40` | `phoc` smooth (`30-44 FPS`), zero SF stalls, but `glmark2` hit 1x `DEVICE_LOST` at `t~80s`; zero-copy FPS regressed to `40` |
| **D1** | `0001-0008, 0014` (`fa8d2d97...`, no `0009-0013`) | `LOW` (2) all | ON (all) | **FAIL** (aborted at `19 s`) | `7307` (plus `1x` >10s timeout) | `1` | `0` | — | `phoc` stalled `18.425 s`, `t=2s` screencap `10002 ms` timeout |
| **D2** | `0001-0008, 0014-0015` (`d2ba8489...`, no `0009-0013`) | `LOW` (2) all | `phoc` ON, clients OFF | **FAIL** (aborted at `26 s`) | `7614` (plus `1x` >10s timeout) | `1` | `0` | — | `phoc` stalled `18.411 s`, `t=8s` screencap `10004 ms` timeout |
| **D3** | `0001-0008, 0014-0015` (`d2ba8489...`, no `0009-0013`) | `LOW` (2) all | `phoc` OFF, clients ON | SF OK (`90 s`), `phoc` `DEVICE_LOST` | `667` | `0` | `0` | — | SurfaceFlinger stayed fast (`667 ms` max), but without `0009-0013`, `phoc` hit `timeout on subqueue 0 -> DEVICE LOST` and `glmark2` dropped to `2 FPS` |
| **E1** | `0001-0015` (`a38109a2...`) | `LOW` (2) all | OFF (all) | **PASS** (`90 s`) | `945` | `0` | `0` | `35` | Zero `phoc` stalls and zero `DEVICE_LOST` (`glmark2` blur `54 FPS`), but `0006` CPU wait in clients drops `phone-app-zc.sh` to `35 FPS` |
| **E2** | `0001-0015` (`a38109a2...`) | `LOW` (2) all | `phoc` OFF, clients ON | **PASS** (`91 s`) | `844` | `0` | `0` | `72` | Zero `phoc` stalls or `DEVICE_LOST`, `glmark2` blur `100 FPS`; `phoc` at `LOW` prio + sync wait caps single-client `phone-app-zc.sh` at `72 FPS` |
| **Fallback (`GSK_RENDERER=cairo`)** | `0001-0015` (`a38109a2...`) + `E3` compositor env | `phoc` `HIGH`, clients `LOW` | `phoc` OFF (`0`), clients ON | **PASS** (`61 s`) | `910` | `0` | `0` | — | GTK4 apps render on CPU (`cairo`) while `phoc`, `krita`, `glmark2`, `vkcube` stay safe |
| **E3** | `0001-0015` (`a38109a2...`) | `phoc` `HIGH` (0), clients `LOW` (2) | `phoc` OFF (`0`), clients ON | **PASS** (`181 s`) | `512` | `0` | `0` | `103` cool / `96` post-181s | Zero `phoc` stalls or `DEVICE_LOST`; `glFinish()` in `phoc` dips warm post-181s FPS to `96` (`<100` gate) |
| **E4 (Shipped default)** | `0001-0015` (`b2c4fa5a...`) + `ahb_zc` 50 ms `poll()` | **`phoc` `HIGH` (0), clients `LOW` (2)** | **`phoc` `eventfd`, clients ON** | **PASS** (`180 s`, `COMPOSITOR_RESTART_OK=1`) | `570` | `0` | `0` | `114` cool / `110` post-180s | `eventfd` worker + `ahb_zc` `poll()` avoids both `0008` KCPU `12.29 s` stalls and `glFinish()` CPU blocking; `110 FPS` (`108/110/113`) immediately after 180 s load |

## Root Cause Conclusions

1. **KCPU `sync_file` fences in `phoc -> SurfaceFlinger` (`0008`) caused the 12.29–18.4 s stalls and SF timeouts**: Exporting `kbase_kmod_csf_export_cqs64_fence()` (`CQS_WAIT + FENCE_SIGNAL` on a single per-process KCPU queue) from `phoc` and forwarding that fence FD into `ASurfaceTransaction_setBuffer` caused SurfaceFlinger and `phoc` to stall for `12.29 s` / `18.4 s` whenever multiple PanVK clients contended (`A`, `B1`, `B2`, `D1`, `D2`). Bounded `poll(50ms)` in `lodos-wl` `ahb_zc.rs` protects SurfaceFlinger, while switching `phoc` (`lodos-phoc.service`) to `PANVK_KBASE_SYNC_FILE=eventfd` (`0015`) eliminates both the KCPU queue stall and `glFinish()` blocking (`570 ms` max screencap over 180 s, `FAIL=0`, `FPS_APP=110` even hot).
2. **Same-queue GPU semaphore waits + pipelined tiler heap renewal (`0009-0013`) prevent client `DEVICE_LOST`**: Without `0009-0013` (`C1`, `D3`), concurrent load caused `timeout on subqueue 0 -> DEVICE_LOST`; keeping `0009-0013` enabled alongside `0008` for clients eliminated `DEVICE_LOST` (`E1`, `E2`, `E3`, `E4`).
3. **CSF Group Priority separation (`0014`) protects SurfaceFlinger without starving `phoc`**: Leaving all clients at `HIGH` (`0`) lets heavy apps starve SurfaceFlinger, whereas defaulting guest clients to `LOW` (`2`) via `LODOS_KBASE_GROUP_PRIO` and running `phoc` at `HIGH` (`0`) lets Mali CSF preempt guest apps in favor of Android UI and `phoc` (`FPS_APP=110-114`, `SYS_ANR=0`).
