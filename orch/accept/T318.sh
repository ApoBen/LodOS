#!/bin/bash
set -e; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
out=$(timeout 900 scripts/phone-app-shim-check.sh 2>&1) || { tail -25 <<<"$out"; echo FAIL run; exit 1; }
grep -q '^SESSION_BUS_ENV=unix:path=/run/lodos/session_bus' <<<"$out" || { tail -25 <<<"$out"; echo FAIL env; exit 1; }
grep -q '^SHIM_ACTIVATED=1$' <<<"$out" || { tail -25 <<<"$out"; echo FAIL activate; exit 1; }
echo PASS
