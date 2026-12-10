#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)/native/lodos-audio-relay"
cargo test --offline -q >/tmp/t602.$$ 2>&1 || { tail -5 /tmp/t602.$$; rm -f /tmp/t602.$$; echo "cargo test fail"; exit 1; }
rm -f /tmp/t602.$$
[ "$(grep -c '#\[test\]' src/main.rs)" -ge 8 ] || { echo "need >=8 #[test]"; exit 1; }
echo PASS
