#!/usr/bin/env python3
# check-arch-paths.py: find stale paths in docs/ARCHITECTURE.md

import sys
import os
import re
import subprocess

if __name__ == "__main__":
    root = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), "..")
    if not os.path.isabs(root):
        root = os.path.abspath(root)

    arch_path = os.path.join(root, "docs", "ARCHITECTURE.md")
    if not os.path.isfile(arch_path):
        print(f"ERROR: {arch_path} not found", file=sys.stderr)
        sys.exit(1)

    missing = []
    with open(arch_path, "r", encoding="utf-8") as f:
        for line_num, line in enumerate(f, 1):
            # Backticked tokens with '/' and not starting with http, only clear paths
            matches = re.findall(r"`((?:android|native|scripts|data|tools|tests|docs|patches)/[^`/]+(?:/[^`]*)?)`", line)
            for token in matches:
                if token.startswith("http"):
                    continue
                # Skip tokens that contain spaces (command invocations)
                if " " in token:
                    continue
                path = token.rstrip("/")
                # Check if path exists in git (as file or directory)
                for test_path in [path, f"{path}/*"]:
                    result = subprocess.run(
                        ["git", "-C", root, "ls-files", "--error-unmatch", "--", test_path],
                        capture_output=True,
                        text=True
                    )
                    if result.returncode == 0:
                        break
                else:
                    missing.append((line_num, path, line.strip()))

    if missing:
        for line_num, path, line in missing:
            print(f"MISSING {line_num}: {path}")
            print(f"  {line}")
        sys.exit(1)
    else:
        print(f"OK {len(missing)} paths")
        sys.exit(0)
