#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Purpose: Build glesprobe (host x86_64 EGL/GLESv2 probe).
# Usage: sh tools/glesprobe/build.sh (no args; outputs ./glesprobe in this dir)
# Needs: pc
set -eu
cd "$(dirname "$0")"
cc -O2 -Wall -Wextra -o glesprobe glesprobe.c -lEGL -lGLESv2
