#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T156: guest-side keyboard env helpers (sourced by scripts/pc-guest-init.sh). No side effects.
# Usage: source scripts/lib/keyboard-env.sh  # then lodos_osk_on / lodos_ime_on / lodos_xkb_layout
# Env from the app (docs/design/ime-bridge.md "Keyboard mode" / "Hardware keyboard layout"):
#   LODOS_OSK=squeekboard|none (1 = legacy alias of squeekboard), LODOS_IME=0|1, XKB_DEFAULT_LAYOUT=<code>

# exit 0 if the on-screen keyboard (squeekboard) should run
lodos_osk_on() {
  case "${LODOS_OSK:-}" in
    squeekboard|1) return 0 ;;
    *) return 1 ;;
  esac
}

# exit 0 if the guest lodos-ime bridge should connect to the app socket
lodos_ime_on() {
  [ "${LODOS_IME:-}" = 1 ]
}

# echo the xkb default layout for physical keyboards (default us)
lodos_xkb_layout() {
  echo "${XKB_DEFAULT_LAYOUT:-us}"
}
