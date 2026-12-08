#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
grep -q "on_unit_exited(&name, pid, None, None)" native/lodos-init/src/supervisor.rs
(cd native/lodos-init && cargo test -q 2>&1 | tail -5)
echo PASS
