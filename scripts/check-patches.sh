#!/usr/bin/env bash
# Verify patches/<project>/*.patch docs against UPSTREAM.md (README presence, patch metadata).
# Usage: scripts/check-patches.sh [repo-root] (default: repo root)
# Needs: pc
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
set -u

ROOT=${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}
PATCH_ROOT="$ROOT/patches"
UPSTREAM="$ROOT/UPSTREAM.md"
failed=0
count=0

if [[ ! -f "$UPSTREAM" ]]; then
  printf 'MISSING UPSTREAM.md\n'
  exit 1
fi

shopt -s nullglob
for project_dir in "$PATCH_ROOT"/*/; do
  patches=("$project_dir"*.patch)
  ((${#patches[@]})) || continue
  project=${project_dir%/}
  project=${project##*/}
  readme="$project_dir/README.md"

  if [[ ! -f "$readme" ]]; then
    printf 'MISSING %s README.md\n' "$project"
    failed=1
    continue
  fi

  for patch in "${patches[@]}"; do
    ((count += 1))
    basename=${patch##*/}
    if ! grep -Fqi -- "$basename" "$readme"; then
      printf 'MISSING %s %s not listed in README.md\n' "$project" "$basename"
      failed=1
    fi
  done

  for term in what why test upstream; do
    if ! grep -Eiq -- "$term" "$readme"; then
      printf 'MISSING %s README.md lacks %s\n' "$project" "$term"
      failed=1
    fi
  done

  if ! grep -Fqi -- "$project" "$UPSTREAM"; then
    printf 'MISSING %s project absent from UPSTREAM.md\n' "$project"
    failed=1
  fi
done

if ((failed)); then
  exit 1
fi
printf 'patches ok %d\n' "$count"
