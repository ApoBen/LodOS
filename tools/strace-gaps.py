#!/usr/bin/env python3
"""Print the longest per-thread syscall gaps and blocking calls in strace -tt -T output."""
import re
import sys

LINE = re.compile(
    r"^(?:(\d+)\s+)?(\d{2}:\d{2}:\d+(?:\.\d+)?)\s+"
    r"([A-Za-z_][A-Za-z_0-9]*)\((.*)$"
)
RESUMED = re.compile(
    r"^(?:(\d+)\s+)?(\d{2}:\d{2}:\d+(?:\.\d+)?)\s+"
    r"<\.\.\.\s+([A-Za-z_][A-Za-z_0-9]*) resumed>.*"
)
DURATION = re.compile(r"<([0-9]+(?:\.[0-9]+)?)>\s*$")


def timestamp(value):
    h, m, s = value.split(":")
    return int(h) * 3600 + int(m) * 60 + float(s)


def main(path):
    previous = {}
    gaps = []
    blocks = []
    with open(path, errors="replace") as stream:
        for line in stream:
            resumed = RESUMED.match(line)
            if resumed:
                pid, stamp, call = resumed.groups()
                pid = pid or "?"
                now = timestamp(stamp)
                duration_match = DURATION.search(line.rstrip())
                duration = float(duration_match.group(1)) if duration_match else 0.0
                if duration_match:
                    blocks.append((duration, pid, call, "(resumed syscall)"))
                # The preceding syscall entry was unfinished; its elapsed time is
                # the syscall duration, not idle time between syscalls.
                previous[pid] = (now, f"{call}(resumed)")
                continue
            match = LINE.match(line)
            if not match:
                continue
            pid, stamp, call, args = match.groups()
            pid = pid or "?"
            now = timestamp(stamp)
            if "<unfinished ...>" in line:
                continue
            duration_match = DURATION.search(line.rstrip())
            duration = float(duration_match.group(1)) if duration_match else 0.0
            if duration_match:
                blocks.append((duration, pid, call, args.split(")", 1)[0]))
            if pid in previous:
                end, prev_call = previous[pid]
                gap = now - end
                if gap > 0.05:
                    gaps.append((gap, pid, prev_call))
            previous[pid] = (now + duration, f"{call}({args.split(')', 1)[0]})")

    print("Largest gaps between consecutive syscalls per thread:")
    for gap, pid, call in sorted(gaps, reverse=True)[:15]:
        print(f"GAP_MS={gap * 1000:.1f} PID={pid} AFTER={call[:180]}")
    print("Longest individual blocking syscalls:")
    for duration, pid, call, args in sorted(blocks, reverse=True)[:15]:
        print(f"BLOCK_MS={duration * 1000:.1f} PID={pid} CALL={call}({args[:180]})")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit(f"usage: {sys.argv[0]} STRACE_LOG")
    main(sys.argv[1])
