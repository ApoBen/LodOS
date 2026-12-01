#!/bin/bash
# resource: runs ./gradlew (gradle lane)
set -e; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)/android"
./gradlew -q :app:lintDebug >/tmp/t294.log 2>&1 || { tail -30 /tmp/t294.log; echo FAIL; exit 1; }
echo PASS
