#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
set -eu
cd "$(dirname "$0")"
cc -O2 -Wall -Wextra -o glesprobe glesprobe.c -lEGL -lGLESv2
