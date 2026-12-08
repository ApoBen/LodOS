# LodOS PC Self-Test Suite & CI

Run pure-PC verification checks with no phone, tablet, GPU, or network access required.

## How to run

From the repository root:

```bash
bash scripts/selftest.sh
```

Each check emits one status line:

- `[PASS] <name>`
- `[FAIL] <name>: <tail>`
- `[SKIP] <name> (<reason>)`

The final line is:

```text
SELFTEST pass=<n> fail=<n> skip=<n>
```

`scripts/selftest.sh` exits `0` when `fail=0` and `1` otherwise. All temporary binaries and bytecode caches are created in a `mktemp -d` directory and removed on exit.

## Checks covered

| Check | What it verifies | Tool / input |
| :--- | :--- | :--- |
| `bash-syntax` | Syntax check (`bash -n`) across all tracked `scripts/*.sh` and `scripts/**/*.sh`. | `bash`, `git ls-files` |
| `py_compile` | Bytecode compilation (`python3 -m py_compile`) for all tracked `*.py` outside `orch/`. | `python3` |
| `check-patches` | Validates `patches/*/README.md` and `UPSTREAM.md` alignment. | `scripts/check-patches.sh` |
| `check-patch-docs` | Ensures every `patches/*/` directory has a `README.md` citing all `.patch`/`.diff` files and `what`/`why`/`test`/`upstreamable`. | `scripts/check-patch-docs.py` |
| `vk-gap-synthetic` | Verifies `tools/vk-gap.py` returns `init=yes missing=0 unknown=0` on a synthetic all-supported input for `data/vk-requirements/dxvk-2.7.1.json`. | `tools/vk-gap.py` |
| `vk-gap-mali` | Runs `tools/vk-gap.py` against `docs/research/mali-g720-vk.json` for DXVK 2.7.1 and vkd3d-proton 3.1. | `tools/vk-gap.py` |
| `license-audit` | Runs `tools/license-audit.py` across tracked files and confirms `incompat=0`. | `tools/license-audit.py` |
| `pe-chpe` | Verifies `tools/pe-chpe.py` rejects non-PE input (exit `2`) and detects `CHPEMetadataPointer` (`arm64ec=yes`) on a synthetic PE32+ image. | `tools/pe-chpe.py` |
| `vk-bridge-transport` | Compiles and runs the `memfd` SPSC ring + `SCM_RIGHTS` socket test (`native/vk-bridge/test/transport_test.c`) when `gcc` is available. | `gcc` |
| `lodos-fg-flow` | Compiles and runs the CPU optical-flow reference test (`native/lodos-fg/flow/test_flow.c`) when `gcc` is available. | `gcc` |
| `lodos-fg-mid` | Compiles and runs the midpoint interpolation reference test (`native/lodos-fg/flow/test_mid.c`) when `gcc` is available. | `gcc` |
| `ci-native` | Runs `scripts/ci-native.sh` (Rust host unit tests for `lodos-init`, `lodos-rootfs`, `lodos-audio`, `lodos-audio-relay`, `lodos-wl --features headless`, `lodos-ime`) when `cargo` is installed. | `cargo` |

## Skipped checks when tools are absent

- `ci-native` is marked `[SKIP]` when `cargo` is not installed on the host.
- `vk-bridge-transport`, `lodos-fg-flow`, and `lodos-fg-mid` are marked `[SKIP]` when `gcc` is not installed.

## GitHub Actions CI

`.github/workflows/ci.yml` runs on `push` and `pull_request` (`ubuntu-latest`):

1. `selftest`: sets up Python 3.12, stable Rust (with the `x86_64-unknown-linux-musl` target), checks out the pinned Vulkan-Headers, and runs `bash scripts/selftest.sh` (which also runs `scripts/ci-native.sh`).
2. `android`: sets up JDK 17, builds the debug APK (`./gradlew assembleDebug -PskipNative=true`) and runs `./gradlew testDebugUnitTest -PskipNative=true`; both are required. `-PskipNative=true` skips NDK/staged native artefacts, which CI does not have.
