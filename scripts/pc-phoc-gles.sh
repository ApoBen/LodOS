#!/usr/bin/env bash
# T089 requires a working host Vulkan device and wlroots SHM readback patch.
# Refuse to claim a GPU capture when this runner cannot provide that path.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

if [ ! -d /dev/dri ]; then
  echo "T089 blocked: /dev/dri is absent; Zink cannot enumerate a host Vulkan GPU." >&2
  echo "No wlroots SHM readback implementation or validated GLES phoc frame is available." >&2
  exit 2
fi

echo "T089 blocked: GPU device exists, but the wlroots 0.18 SHM readback patch and runtime validation are not implemented." >&2
exit 2
