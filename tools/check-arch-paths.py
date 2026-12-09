#!/usr/bin/env python3 -I
"""Check that all backticked repo-relative paths in docs/ARCHITECTURE.md exist."""

import subprocess
import sys
from pathlib import Path

ROOT_RE = r"`([a-zA-Z0-9_/-]+)`"
HTTP_PREFIX = ("http://", "https://")
ENTRY = Path(__file__).parent.parent.parent

def collect_backticks(text: str) -> list[str]:
    """Extract backtick-quoted tokens containing '/' from markdown text."""
    tokens = []
    for m in ROOT_RE.finditer(text):
        token = m.group(1).strip("/")
        if "/" not in token:
            continue
        if token.startswith(HTTP_PREFIX):
            continue
        tokens.append(token)
    return tokens

def path_exists(root: Path, token: str) -> bool:
    """Check if a token, interpreted as a repo-relative path, exists."""
    if token.startswith(("/")):
        return (root / token).exists()
    return (root / token).exists()

def main(argv: list[str] | None = None) -> int:
    if argv is None:
        argv = sys.argv[1:]
    root = Path(argv[0]) if argv else ENTRY.parent.parent
    if not root.is_dir():
        print(f"error: directory not found: {root}", file=sys.stderr)
        return 2

    arch_path = root / "docs" / "ARCHITECTURE.md"
    if not arch_path.exists():
        print(f"error: ARCHITECTURE.md not found: {arch_path}", file=sys.stderr)
        return 2

    text = arch_path.read_text(encoding="utf-8")
    tokens = collect_backticks(text)

    missing = []
    for token in tokens:
        if not path_exists(root, token):
            missing.append(token)

    if missing:
        for t in sorted(set(missing)):
            print(f"MISSING {t}")
        print(f"FAIL: {len(missing)} missing paths out of {len(tokens)}")
        return 1

    print(f"OK {len(tokens)} paths")
    return 0

if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
