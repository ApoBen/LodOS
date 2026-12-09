#!/usr/bin/env python3 -I
"""
Check that every backticked path in docs/ARCHITECTURE.md exists.
"""

import sys
import os
from pathlib import Path


def find_missing_paths(root: Path, text: str) -> list[tuple[str, str]]:
    """Find missing paths in ARCHITECTURE.md."""
    import re

    # Pattern for backtick-quoted paths with / (not http links, not template placeholders)
    # Match: `path/to/something` or `path/to/something/`
    # Exclude: <placeholders> and generic named dirs like native/, android/, scripts/, etc.
    pattern = r"`((?:native|android|scripts|tools|tests|data|patches|docs|build|third_party)/[^`/]+/[^`]+)`"
    missing = []

    for match in re.finditer(pattern, text):
        token = match.group(1)

        # Skip http links
        if token.startswith("http"):
            continue

        # Skip tokens without /
        if "/" not in token:
            continue

        # Strip trailing /
        path = token.rstrip("/")

        full_path = root / path

        if not full_path.exists():
            # Check if it was moved (git ls-files)
            result = subprocess.run(
                ["git", "ls-files", path],
                capture_output=True,
                text=True,
                check=False,
            )
            if result.returncode == 0:
                moved_path = result.stdout.strip()
                if moved_path:
                    # Print as suggestion
                    print(f"HINT: {token} -> {moved_path}")
                else:
                    missing.append((token, path))
            else:
                missing.append((token, path))

    return missing


if __name__ == "__main__":
    import subprocess

    subprocess.run(["chmod", "+x", __file__])

    if len(sys.argv) > 1:
        root = Path(sys.argv[1]).resolve()
    else:
        root = Path(__file__).resolve().parent.parent

    # Read ARCHITECTURE.md
    arch_path = root / "docs" / "ARCHITECTURE.md"
    if not arch_path.exists():
        print(f"ERROR: {arch_path} does not exist", file=sys.stderr)
        sys.exit(1)

    with open(arch_path) as f:
        text = f.read()

    missing = find_missing_paths(root, text)

    if missing:
        for token, _ in missing:
            print(f"MISSING {token}")
        sys.exit(1)

    print(f"OK {len(missing)} paths")
