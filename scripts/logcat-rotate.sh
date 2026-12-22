#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Saves the device log, then clears it. A plain "logcat -c" erased the evidence of a rare display disconnect twice.
# Usage: scripts/logcat-rotate.sh adb [-s SERIAL]   -> build/logcat/<time>.log.gz (gitignored, newest 30 kept)
set -euo pipefail
(($#)) || { echo "usage: $0 adb [-s SERIAL]" >&2; exit 2; }
out="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/build/logcat"
mkdir -p "$out"
file="$out/$(date +%Y%m%d-%H%M%S)-$$.log.gz"
if ! "$@" logcat -d -b main,system,crash -v threadtime | gzip > "$file"; then
  rm -f "$file"
  echo "logcat-rotate: log not saved, so it was not cleared" >&2
  exit 1
fi
"$@" logcat -c
ls -1t "$out"/*.log.gz | tail -n +31 | xargs -r rm -f --
