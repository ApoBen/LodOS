# Contributing to LodOS

Thank you for helping build LodOS — a rootless, single-APK Linux desktop for Android.

---

## Development workflow

1. **Fork & branch**: Create a focused topic branch from `master`.
2. **Understand the architecture**: Read `docs/ARCHITECTURE.md` and `docs/BUILDING.md` before modifying core paths.
3. **Keep changes scoped and reusable**:
   - Check existing helpers in `android/`, `native/`, `scripts/`, and `tools/` before writing new utilities.
   - Do not commit secrets, personal device serials, email addresses, or `/home/<user>` paths (enforced by `.githooks/pre-commit`). Use `$ANDROID_SERIAL`, `$HOME`, and repo-relative paths.
   - Never commit `<repo>/third_party/src/` checkouts, `<repo>/build/` outputs, APKs, or `<repo>/orch/local/` files.
   - Keep `orch/tasks/` and `orch/accept/` untouched unless your change is specifically part of orchestrator maintenance.
4. **Verify locally**: Run `bash scripts/selftest.sh` and any relevant host/JVM/device tests before opening a PR.

---

## Coding style

Match the style of the surrounding files in each language:

- **Kotlin (`android/`)**: Standard Kotlin formatting, 4-space indentation, pure JVM logic separated from Android framework classes so unit tests run under `./gradlew testDebugUnitTest` without Robolectric/emulators.
- **Rust (`native/`)**: Standard `rustfmt` conventions, minimal dependencies (`Cargo.lock` committed), doc comments (`//!` / `///`) on modules and public APIs, unit/integration tests under `tests/` or `#[cfg(test)]`.
- **C (`native/`, `tools/`)**: C11 (`-std=c11 -Wall -Wextra`), explicit error handling, 16 KB page-size alignment flags (`-Wl,-z,max-page-size=16384 -Wl,-z,common-page-size=16384`) for Android shared libraries/executables.
- **Python (`scripts/`, `tools/`)**: **Python 3 stdlib only** for repository tools (so scripts run cleanly with `python3 -I` and no virtualenv). Include concise module docstrings and exit-code documentation.
- **Shell (`scripts/`)**: `#!/usr/bin/env bash` (or `#!/bin/sh` for guest `/bin/sh` scripts) on line 1, `set -euo pipefail`, `export LC_ALL=C` when doing `[A-Za-z]` / regex / sort operations (to avoid locale bugs such as `tr_TR`), and `bash -n` clean.

---

## Running self-tests

Before pushing, run the pure-PC self-test suite (requires no phone, tablet, GPU, or network):

```bash
bash scripts/selftest.sh
```

See `docs/SELFTEST.md` for what each check covers. In addition, when Rust or JDK toolchains are installed:

```bash
bash scripts/ci-native.sh
cd android && ./gradlew testDebugUnitTest
```

---

## Third-party code & patch policy

LodOS follows a strict provenance and upstream-first policy for third-party code:

1. **Clones stay untracked**: Upstream repositories are cloned into `<repo>/third_party/src/` (gitignored) by build scripts at pinned commit hashes and recorded in `THIRD_PARTY.md`.
2. **All modifications live in `patches/<project>/`**:
   - Put diffs in `patches/<project>/NNNN-<slug>.patch` (`git format-patch` style against the pinned upstream commit).
   - Add or update `patches/<project>/README.md` with:
     - Upstream URL, pinned commit, and license.
     - Per-patch fields: **What** changed, **Why** (bug/missing feature + how to reproduce), **Test** (how it was verified), and **Upstreamable** (`yes`/`no` + reason).
   - If a patch is marked `upstreamable: yes`, ensure a corresponding row exists in `UPSTREAM.md` (`status: candidate`). Do not open upstream PRs/issues autonomously without maintainer review.
3. **Verify patch documentation**:
   ```bash
   bash scripts/check-patches.sh
   python3 -I scripts/check-patch-docs.py .
   ```

---

## Licensing & SPDX headers

LodOS is licensed under **`GPL-3.0-or-later`** (`LICENSE`).

- **Only GPL-3.0-compatible third-party code** may be shipped or linked (e.g. MIT, BSD, Apache-2.0, ISC, Zlib, LGPL-2.1/3.0, GPL-2.0-or-later, GPL-3.0). Proprietary, `CC-BY-NC`, or license-less code must never be shipped in the APK or tracked in the repo (note `patches/panvk-kbase/README.md` for local-only kbase rules).
- **SPDX headers required**: Every own source file must carry:
  - `SPDX-License-Identifier: GPL-3.0-or-later`
  - `Copyright (C) 2026 LodOS contributors`
  Place them at the top (after `#!/...`, `<?xml ...?>`, or GLSL `#version ...`).
- **Run the license audit**:
  ```bash
  python3 -I tools/license-audit.py .
  ```
  Must report `nospdx=0` and `incompat=0`.

---

## Pull request checklist

Before opening a PR, verify every item below:

- [ ] `bash scripts/selftest.sh` passes (`fail=0`).
- [ ] `python3 -I tools/license-audit.py .` reports `nospdx=0` and `incompat=0`.
- [ ] `python3 -I scripts/check-patch-docs.py .` and `bash scripts/check-patches.sh` pass if you touched `patches/` or `UPSTREAM.md`.
- [ ] New Rust or Kotlin logic includes unit tests (`scripts/ci-native.sh` / `./gradlew testDebugUnitTest`).
- [ ] Commit messages are concise and scoped (`<component>: <what changed>`).
- [ ] No secrets, device serials, `/home/<user>` paths, or untracked build artifacts are staged.

---

## AI-assisted contributions

AI coding assistants are welcome in LodOS development, provided that:
- Every line of generated code, documentation, and patch metadata is **human-reviewed and verified** against actual files and test runs.
- Commits accurately report what was run and observed (do not fabricate test results, upstream behavior, or benchmark numbers).
- Third-party license provenance and SPDX rules are respected.

---

## Reporting device test results

When sharing results from a real Android phone or tablet (e.g. in an issue or PR), include the output of `adb shell getprop` fields (never personal serials) using this template:

```markdown
### Device Test Report
- **Device**: <Manufacturer / Model> (e.g. POCO X7 Pro / Galaxy Tab S9 Ultra)
- **SoC / GPU**: <SoC, Mali/Adreno model>
- **Android / SDK**: <Android version, API level, 4K/16K page size>
- **Commit / APK**: <git short SHA or build flags, e.g. -Plodos.panvkDir=...>
- **Test run**: <script or feature tested, e.g. scripts/phone-desktop.sh>
- **Result**: PASS / FAIL
- **Logs / Notes**: <relevant logcat or guest log excerpt, redacted>
```
