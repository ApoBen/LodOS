#!/bin/sh
set -eu
cd "$(dirname "$0")"
cc -O2 -Wall -Wextra -o glesprobe glesprobe.c -lEGL -lGLESv2
