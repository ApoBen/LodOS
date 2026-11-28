#!/usr/bin/env bash
# Coordinator: tasks worth a Google AI Mode research hint (open, no RESEARCH HINT yet, attempts>=2 or GPU/bridge work).
cd /mnt/SSD/LodOS
for f in $(grep -l '^status: \(todo\|doing\)' orch/tasks/T*.md); do
  grep -q 'RESEARCH HINT' "$f" && continue
  a=$(grep -m1 '^attempts:' "$f" | awk '{print $2}')
  if [ "${a:-0}" -ge 2 ] || grep -qiE 'vulkan|zink|venus|turnip|gpu|egl|ahardwarebuffer|wlroots' "$f"; then
    echo "$(basename "$f" .md) a=$a $(grep -m1 '^title:' "$f" | cut -c8-100)"; fi
done
