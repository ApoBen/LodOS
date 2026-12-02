#!/bin/bash
set -e; cd "$(git rev-parse --show-toplevel)/android"
timeout 580 ./gradlew --offline -q :app:testDebugUnitTest --tests '*Shim*' >/tmp/t312.log 2>&1 || { tail -20 /tmp/t312.log; echo FAIL; exit 1; }
echo PASS
