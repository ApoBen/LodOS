#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Frame timing analyzer for LodOS logs, glmark2 output, and gfxinfo framestats."""

from __future__ import annotations

import argparse
import json
import math
import re
import statistics
import sys
from pathlib import Path
from typing import Any

FRAME_RE = re.compile(r"^\s*FRAME\s+(?P<body>.+?)\s*$")
KV_RE = re.compile(r"([A-Za-z0-9_]+)=([^\s]+)")
GLMARK2_RE = re.compile(
    r"^\s*\[(?P<scene>[^\]]+)\]\s+[^:]*:\s*FPS:\s*(?P<fps>[0-9]+(?:\.[0-9]+)?)\s+FrameTime:\s*(?P<ft>[0-9]+(?:\.[0-9]+)?)\s*ms\b"
)


def percentile(sorted_vals: list[float], pct: float) -> float:
    """Compute linear-interpolated percentile in [0, 100] from a sorted non-empty list."""
    if not sorted_vals:
        return 0.0
    if len(sorted_vals) == 1:
        return sorted_vals[0]
    rank = (pct / 100.0) * (len(sorted_vals) - 1)
    lo = math.floor(rank)
    hi = math.ceil(rank)
    frac = rank - lo
    return sorted_vals[lo] * (1.0 - frac) + sorted_vals[hi] * frac


def _parse_gfxinfo_row(cols: list[str], idx_completed: int, idx_vsync: int) -> int | None:
    if len(cols) <= max(idx_completed, idx_vsync):
        return None
    try:
        completed = int(cols[idx_completed]) if idx_completed >= 0 else 0
        vsync = int(cols[idx_vsync]) if idx_vsync >= 0 else 0
    except ValueError:
        return None
    ts = completed if completed > 0 else vsync
    return ts if ts > 0 else None


def parse_lines(lines: list[str]) -> dict[str, dict[str, Any]]:
    """Parse FRAME, glmark2, and Android gfxinfo framestats lines grouped by source."""
    buckets: dict[str, dict[str, Any]] = {}

    def ensure_bucket(name: str) -> dict[str, Any]:
        if name not in buckets:
            buckets[name] = {
                "timestamps_ns": [],
                "direct_dt_ms": [],
                "gpu_ms": [],
                "frames": 0,
            }
        return buckets[name]

    in_profile = False
    idx_completed = -1
    idx_vsync = -1

    for raw in lines:
        line = raw.strip()
        if not line:
            in_profile = False
            continue

        if line == "---PROFILEDATA---":
            in_profile = not in_profile
            idx_completed = -1
            idx_vsync = -1
            continue

        if in_profile:
            if line.startswith("Flags,"):
                headers = [h.strip() for h in line.split(",")]
                idx_completed = headers.index("FrameCompleted") if "FrameCompleted" in headers else -1
                idx_vsync = headers.index("Vsync") if "Vsync" in headers else -1
                continue
            if idx_completed >= 0 or idx_vsync >= 0:
                cols = [c.strip() for c in line.rstrip(",").split(",")]
                ts = _parse_gfxinfo_row(cols, idx_completed, idx_vsync)
                if ts is not None:
                    b = ensure_bucket("gfxinfo")
                    b["timestamps_ns"].append(ts)
                    b["frames"] += 1
                continue

        m_frame = FRAME_RE.match(line)
        if m_frame:
            kvs = dict(KV_RE.findall(m_frame.group("body")))
            if "t_ns" not in kvs:
                continue
            try:
                t_ns = int(kvs["t_ns"])
            except ValueError:
                continue
            src = kvs.get("src", "default")
            b = ensure_bucket(src)
            b["timestamps_ns"].append(t_ns)
            b["frames"] += 1
            if "gpu_ms" in kvs:
                try:
                    b["gpu_ms"].append(float(kvs["gpu_ms"]))
                except ValueError:
                    pass
            continue

        m_glm = GLMARK2_RE.match(line)
        if m_glm:
            ft_ms = float(m_glm.group("ft"))
            b = ensure_bucket("glmark2")
            b["direct_dt_ms"].append(ft_ms)
            b["frames"] += 1
            continue

    return buckets


def compute_source_stats(src: str, data: dict[str, Any]) -> dict[str, Any]:
    """Compute timing summary metrics from parsed timestamps or direct frametimes."""
    ts: list[int] = data["timestamps_ns"]
    dt_ms: list[float] = list(data["direct_dt_ms"])
    duration_s = 0.0

    if len(ts) >= 2:
        ts_deltas = [(ts[i] - ts[i - 1]) / 1_000_000.0 for i in range(1, len(ts)) if ts[i] > ts[i - 1]]
        dt_ms.extend(ts_deltas)
        duration_s += max(0, ts[-1] - ts[0]) / 1_000_000_000.0
    elif data["direct_dt_ms"]:
        duration_s += sum(data["direct_dt_ms"]) / 1000.0

    frames = int(data["frames"])
    if not dt_ms:
        out: dict[str, Any] = {
            "src": src,
            "frames": frames,
            "intervals": 0,
            "duration_s": round(duration_s, 6),
            "avg_fps": 0.0,
            "p50_ms": 0.0,
            "p95_ms": 0.0,
            "p99_ms": 0.0,
            "max_ms": 0.0,
            "jank_count": 0,
            "stutter_pct": 0.0,
            "pacing_stddev_ms": 0.0,
        }
        if data["gpu_ms"]:
            out["gpu_avg_ms"] = round(statistics.fmean(data["gpu_ms"]), 4)
        return out

    if data["direct_dt_ms"] and len(ts) < 2:
        duration_s = sum(dt_ms) / 1000.0

    sorted_dt = sorted(dt_ms)
    mean_dt = statistics.fmean(dt_ms)
    avg_fps = (1000.0 / mean_dt) if mean_dt > 0.0 else 0.0
    p50 = percentile(sorted_dt, 50.0)
    p95 = percentile(sorted_dt, 95.0)
    p99 = percentile(sorted_dt, 99.0)
    max_ms = sorted_dt[-1]
    jank_thresh = 1.5 * p50
    jank_count = sum(1 for d in dt_ms if d > jank_thresh)
    stutter_pct = (100.0 * jank_count) / len(dt_ms)
    stddev = statistics.pstdev(dt_ms) if len(dt_ms) >= 2 else 0.0

    out = {
        "src": src,
        "frames": frames,
        "intervals": len(dt_ms),
        "duration_s": round(duration_s, 6),
        "avg_fps": round(avg_fps, 4),
        "p50_ms": round(p50, 4),
        "p95_ms": round(p95, 4),
        "p99_ms": round(p99, 4),
        "max_ms": round(max_ms, 4),
        "jank_count": jank_count,
        "stutter_pct": round(stutter_pct, 4),
        "pacing_stddev_ms": round(stddev, 4),
    }
    if data["gpu_ms"]:
        out["gpu_avg_ms"] = round(statistics.fmean(data["gpu_ms"]), 4)
    return out


def analyze_file(path: Path) -> list[dict[str, Any]]:
    lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
    buckets = parse_lines(lines)
    results = []
    for src, data in sorted(buckets.items()):
        row = compute_source_stats(src, data)
        row["file"] = str(path)
        results.append(row)
    return results


def _collapse_file_stats(rows: list[dict[str, Any]], label: str) -> dict[str, Any]:
    if not rows:
        return {
            "src": label,
            "frames": 0,
            "intervals": 0,
            "duration_s": 0.0,
            "avg_fps": 0.0,
            "p50_ms": 0.0,
            "p95_ms": 0.0,
            "p99_ms": 0.0,
            "max_ms": 0.0,
            "jank_count": 0,
            "stutter_pct": 0.0,
            "pacing_stddev_ms": 0.0,
        }
    return max(rows, key=lambda r: r["frames"])


def compare_stats(path_a: Path, path_b: Path) -> dict[str, Any]:
    rows_a = analyze_file(path_a)
    rows_b = analyze_file(path_b)
    if not rows_a or not rows_b:
        raise ValueError("both --compare files must contain at least one parseable frame")

    a = _collapse_file_stats(rows_a, path_a.name)
    b = _collapse_file_stats(rows_b, path_b.name)

    metrics = [
        "avg_fps",
        "p50_ms",
        "p95_ms",
        "p99_ms",
        "max_ms",
        "jank_count",
        "stutter_pct",
        "pacing_stddev_ms",
    ]
    deltas: dict[str, dict[str, Any]] = {}
    for m in metrics:
        va = float(a[m])
        vb = float(b[m])
        diff = vb - va
        pct = ((diff / va) * 100.0) if va != 0.0 else (0.0 if vb == 0.0 else None)
        deltas[m] = {
            "a": va,
            "b": vb,
            "delta": round(diff, 4),
            "delta_pct": round(pct, 2) if pct is not None else None,
        }
    return {"file_a": str(path_a), "file_b": str(path_b), "a": a, "b": b, "deltas": deltas}


def format_text_report(rows: list[dict[str, Any]]) -> str:
    lines = []
    hdr = (
        f"{'SRC':<18} {'FRAMES':>7} {'DUR(s)':>8} {'FPS':>8} "
        f"{'P50':>8} {'P95':>8} {'P99':>8} {'MAX':>8} {'JANK':>6} {'STUT%':>7} {'STD':>8}"
    )
    lines.append(hdr)
    lines.append("-" * len(hdr))
    for r in rows:
        label = f"{Path(r['file']).name}:{r['src']}" if len(rows) > 1 else r["src"]
        if len(label) > 18:
            label = label[:17] + "~"
        lines.append(
            f"{label:<18} {r['frames']:>7d} {r['duration_s']:>8.3f} {r['avg_fps']:>8.2f} "
            f"{r['p50_ms']:>8.3f} {r['p95_ms']:>8.3f} {r['p99_ms']:>8.3f} "
            f"{r['max_ms']:>8.3f} {r['jank_count']:>6d} {r['stutter_pct']:>6.2f}% {r['pacing_stddev_ms']:>8.3f}"
        )
    return "\n".join(lines)


def format_compare_table(cmp_res: dict[str, Any]) -> str:
    lines = [
        f"COMPARE A={cmp_res['file_a']} vs B={cmp_res['file_b']}",
        f"{'METRIC':<18} {'A':>10} {'B':>10} {'DELTA':>10} {'DELTA%':>9}",
        "-" * 61,
    ]
    for metric, vals in cmp_res["deltas"].items():
        pct_s = f"{vals['delta_pct']:+.2f}%" if vals["delta_pct"] is not None else "n/a"
        lines.append(
            f"{metric:<18} {vals['a']:>10.3f} {vals['b']:>10.3f} {vals['delta']:>+10.3f} {pct_s:>9}"
        )
    return "\n".join(lines)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Analyze LodOS / glmark2 / gfxinfo frame timings.")
    parser.add_argument("files", nargs="*", type=Path, help="Input frame timing log files")
    parser.add_argument("--json", action="store_true", help="Emit JSON output")
    parser.add_argument("--compare", nargs=2, metavar=("A", "B"), type=Path, help="Compare log A against B")
    args = parser.parse_args(argv)

    if args.compare:
        for p in args.compare:
            if not p.is_file():
                print(f"error: file not found: {p}", file=sys.stderr)
                return 2
        try:
            cmp_res = compare_stats(args.compare[0], args.compare[1])
        except ValueError as exc:
            print(f"error: {exc}", file=sys.stderr)
            return 1
        if args.json:
            print(json.dumps(cmp_res, indent=2, sort_keys=True))
        else:
            print(format_compare_table(cmp_res))
        return 0

    if not args.files:
        parser.print_usage(sys.stderr)
        return 2

    all_rows: list[dict[str, Any]] = []
    for path in args.files:
        if not path.is_file():
            print(f"error: file not found: {path}", file=sys.stderr)
            return 2
        all_rows.extend(analyze_file(path))

    if not all_rows:
        print("error: no frame timing entries found", file=sys.stderr)
        return 1

    if args.json:
        print(json.dumps({"sources": all_rows}, indent=2, sort_keys=True))
    else:
        print(format_text_report(all_rows))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
