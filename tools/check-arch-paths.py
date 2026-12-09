#!/usr/bin/env python3 -I
"""Check that all backticked repo-relative paths in docs/ARCHITECTURE.md exist."""
import os
import sys
import re
from pathlib import Path

# Valid repo path prefixes (top-level directories)
REPO_PATH_PREFIXES = {
    "android/", "native/", "scripts/", "tools/", "tests/", "data/", "docs/",
    "patches/", "orch/", "third_party/", "build/", "lib/"
}

def main():
    # Default root is parent of tools/ (repo root)
    root = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).parent.parent
    arch_file = root / "docs" / "ARCHITECTURE.md"

    if not arch_file.exists():
        print(f"ERROR: {arch_file} not found", file=sys.stderr)
        sys.exit(1)

    # Extract backticked tokens that look like repo paths (contain /, start with known prefix)
    # Also exclude version numbers, commit hashes, etc.
    pattern = r"`([a-zA-Z0-9_\-\.\/]+)`"
    found = set()
    with open(arch_file, "r", encoding="utf-8") as f:
        for line in f:
            for token in re.findall(pattern, line):
                # Skip http links
                if token.startswith("http"):
                    continue
                # Must contain '/' and match a known repo prefix
                if "/" not in token:
                    continue
                if not any(token.startswith(pfx) for pfx in REPO_PATH_PREFIXES):
                    continue
                # Skip obvious non-paths: version numbers, commit hashes, etc.
                if re.match(r"^\d+\.\d+(\.\d+)?(-[a-z0-9]+)?$", token.split("/")[0]):
                    continue
                if re.match(r"^[0-9a-f]{7,}$", token.split("/")[0]):
                    continue
                found.add(token)

    missing = []
    for token in sorted(found):
        path = root / token
        if not path.exists():
            missing.append((token, str(path)))

    if missing:
        print("MISSING paths:")
        for token, full_path in missing:
            print(f"  {token} -> {full_path}")
        sys.exit(1)

    print(f"OK {len(found)} paths")

if __name__ == "__main__":
    main()
