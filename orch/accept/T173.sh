#!/bin/bash
set -e; set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
cd native/lodos-wl
grep -q 'ahb-import' Cargo.toml || { echo "no feature"; exit 1; }
grep -q eglGetNativeClientBufferANDROID src/ahb_import.rs
grep -q glEGLImageTargetTexture2DOES src/ahb_import.rs
T=$(cargo test --features ahb-import ahb 2>&1) || { tail -30 <<<"$T"; exit 1; }
N=$(grep -oE 'test result: ok\. [0-9]+ passed' <<<"$T" | awk '{s+=$4} END{print s+0}')
[ "$N" -ge 3 ] || { echo "need >=3 ahb tests, got $N"; tail -15 <<<"$T"; exit 1; }
B=$(cargo ndk -t arm64-v8a build --release --features ahb-import 2>&1) || { tail -30 <<<"$B"; echo "ndk build fail"; exit 1; }
cargo build -q 2>&1 | tail -5
echo "tests=$N"; echo PASS
