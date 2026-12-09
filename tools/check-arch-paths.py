#!/usr/bin/env python3
# check-arch-paths.py: find stale paths in docs/ARCHITECTURE.md

import sys
import os
import re

if __name__ == "__main__":
    root = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), "..")
    if not os.path.isabs(root):
        root = os.path.abspath(root)

    arch_path = os.path.join(root, "docs", "ARCHITECTURE.md")
    if not os.path.isfile(arch_path):
        print(f"ERROR: {arch_path} not found", file=sys.stderr)
        sys.exit(1)

    git_files = set(os.path.join(root, f) for f in os.popen(f"git -C {root} ls-files").read().splitlines())

    missing = []
    with open(arch_path, "r", encoding="utf-8") as f:
        for line_num, line in enumerate(f, 1):
            # Backticked tokens with '/' and not starting with http, only clear paths
            matches = re.findall(r"`((?:android|native|scripts|data|tools|tests|docs|patches)/[^`/]+(?:/[^`]*)?)`", line)
            for token in matches:
                if token.startswith("http"):
                    continue
                path = token.rstrip("/")
                full_path = os.path.join(root, path)
                if full_path not in git_files:
                    missing.append((line_num, path, line.strip()))

    if missing:
        for line_num, path, line in missing:
            print(f"MISSING {line_num}: {path}")
            print(f"  {line}")
        sys.exit(1)
    else:
        print(f"OK {len(missing)} paths")
        sys.exit(0)
