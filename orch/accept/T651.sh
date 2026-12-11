#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
[ -x scripts/check-site.sh ] || { echo "no script"; exit 1; }
scripts/check-site.sh || exit 1
tmp=$(mktemp -d); cp -r docs/site $tmp/; sed -i 's/alt="[^"]*"/alt=""/' $tmp/site/index.html
SITE_DIR=$tmp/site scripts/check-site.sh >/dev/null 2>&1 && { echo "script must honour SITE_DIR and fail on empty alt"; rm -rf $tmp; exit 1; }
rm -rf $tmp; echo PASS
