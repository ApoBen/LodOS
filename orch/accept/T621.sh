#!/bin/bash
cd "$(git rev-parse --show-toplevel)"
grep -q "0.1.0-pre-alpha" CHANGELOG.md && [ -s docs/release-notes/0.1.0-pre-alpha.md ] || { echo "changelog/notes missing"; exit 1; }
grep -q "releases/latest/download/LodOS.apk" docs/site/index.html || { echo "no site download"; exit 1; }
! grep -q "No APK has been released" README.md || { echo "README not updated"; exit 1; }
echo PASS
