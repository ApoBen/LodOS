#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
test -f native/vk-bridge/gen/test_gen.py
python3 -I -m py_compile native/vk-bridge/gen/test_gen.py
python3 -I native/vk-bridge/gen/test_gen.py
