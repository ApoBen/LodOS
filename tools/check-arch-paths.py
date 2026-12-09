#!/usr/bin/env python3
"""Check that all backticked repo paths in docs/ARCHITECTURE.md exist."""
import subprocess
import re
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).parent.parent.resolve()
ARCH_DOC = REPO_ROOT / "docs" / "ARCHITECTURE.md"

if not ARCH_DOC.exists():
    print(f"ERROR: {ARCH_DOC} not found", file=sys.stderr)
    sys.exit(1)


def git_ls_files():
    """Return set of all tracked paths."""
    try:
        out = subprocess.check_output(
            ["git", "ls-files"], cwd=REPO_ROOT, text=True
        )
        return set(out.splitlines())
    except subprocess.CalledProcessError as e:
        print(f"ERROR: git ls-files failed: {e}", file=sys.stderr)
        sys.exit(1)


def read_arch_doc():
    """Read docs/ARCHITECTURE.md, return list of (line_no, text) tuples."""
    return list(enumerate(ARCH_DOC.read_text().splitlines(), 1))


def extract_path_candidates(lines):
    """Extract backticked tokens with '/' from ARCHITECTURE.md, filtering macros and system paths."""
    candidates = []
    # Patterns to ignore
    ignored_prefixes = (
        'http://', 'https://',  # URLs
        '<android>', '<repo>', '<filesDir>', '<apk>', '<shmDir>',  # Macros
    )
    ignored_system = (
        '/dev', '/dev/', '/sys', '/sys/', '/proc', '/proc/', '/tmp', '/tmp/',
        '/usr', '/usr/', '/sbin', '/sbin/', '/sdcard', '/sdcard/', '/data', '/data/',
        '/opt', '/opt/', '/etc', '/etc/',  # System paths
    )
    for line_no, text in lines:
        # Find backtick-enclosed tokens
        i = 0
        while True:
            start = text.find('`', i)
            if start == -1:
                break
            end = text.find('`', start + 1)
            if end == -1:
                break
            token = text[start + 1:end]
            # Skip if token looks like command line (contains space and word chars)
            # or environment variable (contains =)
            # or contains glob patterns
            if ' ' in token and re.search(r'\w', token) or '=' in token or '*' in token:
                i = end + 1
                continue
            # Exclude URLs, macros, and system paths
            is_ignored = False
            if token.startswith(ignored_prefixes):
                is_ignored = True
            elif any(token.startswith(p) for p in ignored_system):
                is_ignored = True
            if '/' in token and not is_ignored:
                candidates.append((line_no, token))
            i = end + 1
    return candidates


def resolve_path(token):
    """Resolve token relative to repo root (strip trailing '/')."""
    path = token.rstrip('/')
    return (REPO_ROOT / path).resolve()


def main():
    lines = read_arch_doc()
    candidates = extract_path_candidates(lines)
    all_files = git_ls_files()
    missing = []

    for line_no, token in candidates:
        resolved = resolve_path(token)
        if resolved.name == '.':  # e.g., "tools/"
            # Just check that the parent dir exists
            if not resolved.parent.is_dir():
                missing.append((line_no, token))
        else:
            # Check if path exists as file or directory
            if not (resolved.is_file() or resolved.is_dir()):
                missing.append((line_no, token))
            # If it's a directory, verify at least one file under it is tracked
            elif resolved.is_dir():
                # For directories, check if any file under the resolved path exists
                # Use the token with trailing slash as the prefix
                prefix = token.rstrip('/') + '/'
                if not any(f.startswith(prefix) for f in all_files):
                    missing.append((line_no, token))

    if missing:
        for line_no, token in missing:
            print(f"MISSING {token}")
        sys.exit(1)
    else:
        print(f"OK {len(candidates)} paths")


if __name__ == "__main__":
    main()
