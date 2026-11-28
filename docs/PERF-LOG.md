# LodOS Frame Timing Log Format (`PERF-LOG`)

Shared frame timing specification consumed by `tools/frame-stats.py` to compare
headless, emulator, and on-device rendering stability across `lodos-wl`, `glmark2`,
and Android SurfaceFlinger / `dumpsys gfxinfo`.

## 1. Native `FRAME` Log Format

One frame per line (additional key=value pairs ignored safely):

```text
FRAME t_ns=<monotonic ns> [src=<name>] [gpu_ms=<float>]
```

- `t_ns`: monotonic nanosecond presentation/submission timestamp (`CLOCK_MONOTONIC`).
- `src`: optional producer/surface tag (defaults to `default`). Allows multiplexing
  multiple sources (e.g. `lodos-wl` and `vk-bridge`) inside one log file.
- `gpu_ms`: optional GPU execution time in milliseconds if available from timestamp queries.

Inter-frame intervals are computed per `src` from consecutive timestamps:
`dt_ms[i] = (t_ns[i] - t_ns[i - 1]) / 1_000_000.0`.

## 2. Supported External Formats

### `glmark2` Output

Benchmark lines matching `[<scene>] <tag>: FPS: <N> FrameTime: <X> ms` are parsed
under source `glmark2` (recording reported `FrameTime` samples in milliseconds and
averaging reported `FPS` / frame time).

### Android `dumpsys gfxinfo <pkg> framestats`

CSV blocks enclosed by `---PROFILEDATA---` containing the `Flags,IntendedVsync,...,FrameCompleted`
header are parsed by extracting each valid `FrameCompleted` nanosecond timestamp
(falling back to `Vsync` when `FrameCompleted` is absent or non-positive) under
source `gfxinfo`. Consecutive timestamp deltas yield presentation-to-presentation
frame intervals.

## 3. Metrics Reported by `tools/frame-stats.py`

Per source:

- `frames`: total parsed frame records (note: timestamp sources yield `N - 1` intervals).
- `duration_s`: elapsed span in seconds (`(last_t_ns - first_t_ns) / 1e9`, or sum of sample frame times).
- `avg_fps`: `1000.0 / mean(dt_ms)`.
- `p50_ms`, `p95_ms`, `p99_ms`, `max_ms`: frame-interval percentiles (linear interpolation) and maximum.
- `jank_count`: count of frame intervals strictly exceeding `1.5 * p50_ms`.
- `stutter_pct`: `100.0 * jank_count / interval_count`.
- `pacing_stddev_ms`: population standard deviation of frame intervals in milliseconds.

## 4. Usage Examples

```bash
python3 -I tools/frame-stats.py tests/fixtures/frame-stats/01-steady-60.log
python3 -I tools/frame-stats.py tests/fixtures/frame-stats/03-jittery-stutter.log --json
python3 -I tools/frame-stats.py --compare tests/fixtures/frame-stats/01-steady-60.log tests/fixtures/frame-stats/03-jittery-stutter.log
```
