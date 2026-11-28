#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Check that every patches/<project>/ directory has a README.md documenting its patches."""

from pathlib import Path
import sys

REQUIRED_WORDS = ("what", "why", "test", "upstreamable")


def check_repo(root: Path) -> int:
    patches_dir = root / "patches"
    if not patches_dir.is_dir():
        print(f"patches: directory not found under {root}")
        return 1

    problems: list[str] = []
    project_count = 0
    patch_count = 0

    for project_dir in sorted(p for p in patches_dir.iterdir() if p.is_dir()):
        project_count += 1
        patches = sorted(
            f for f in project_dir.iterdir()
            if f.is_file() and f.suffix in (".patch", ".diff")
        )
        patch_count += len(patches)
        readme = project_dir / "README.md"

        if not readme.is_file():
            problems.append(f"patches/{project_dir.name}/README.md: missing README.md")
            continue

        readme_text = readme.read_text(encoding="utf-8", errors="replace")
        readme_lower = readme_text.lower()

        for patch in patches:
            if patch.name not in readme_text:
                problems.append(
                    f"patches/{project_dir.name}/{patch.name}: not mentioned in README.md"
                )

        for word in REQUIRED_WORDS:
            if word not in readme_lower:
                problems.append(
                    f"patches/{project_dir.name}/README.md: missing required word '{word}'"
                )

    if problems:
        for line in problems:
            print(line)
        return 1

    print(f"OK {project_count} projects {patch_count} patches")
    return 0


def main() -> int:
    root = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parent.parent
    return check_repo(root)


if __name__ == "__main__":
    sys.exit(main())
