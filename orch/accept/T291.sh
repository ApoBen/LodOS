#!/bin/bash
set -e
cd "$(git rev-parse --show-toplevel)"
out=$(bash scripts/native-health.sh 2>&1) || { echo "$out" | tail -20; exit 1; }
echo "$out" | grep -q '^OK ' && ! echo "$out" | grep -q '^FAIL ' && echo PASS
