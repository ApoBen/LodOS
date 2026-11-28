#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
for f in scripts/collect-device-info.sh tools/device-report.py tools/test_device_report.py; do [ -f $f ] || { echo "no $f"; exit 1; }; done
bash -n scripts/collect-device-info.sh
for k in serialno imei mac; do grep -qi "$k" scripts/collect-device-info.sh || { echo "privacy filter $k"; exit 1; }; done
n=$(ls tests/fixtures/device-info/ | wc -l); [ $n -ge 6 ] || { echo "fixtures $n"; exit 1; }
grep -rqiE 'ro\.serialno=[A-Z0-9]{8,}' tests/fixtures/device-info/ && { echo "serial in fixture"; exit 1; }
python3 tools/test_device_report.py 2>&1 | tail -3
c=0; for f in tests/fixtures/device-info/*; do O=$(python3 -I tools/device-report.py "$f"); grep -qE '^VERDICT (works|likely|partial|unsupported) driver=(turnip|panvk-kbase|none) reason=' <<<"$O" || { echo "bad verdict $f"; exit 1; }; c=$((c+1)); done
v=$(for f in tests/fixtures/device-info/*; do python3 -I tools/device-report.py "$f" | grep -oE '^VERDICT [a-z]+'; done | sort -u | wc -l); [ $v -ge 3 ] || { echo "verdicts not diverse"; exit 1; }
python3 -I tools/device-report.py "$(ls tests/fixtures/device-info/* | head -1)" --markdown | grep -q '^|' || { echo markdown; exit 1; }
grep -q device-report scripts/selftest.sh && grep -qi 'report your device' docs/DEVICES.md || { echo "selftest/docs"; exit 1; }
echo PASS
