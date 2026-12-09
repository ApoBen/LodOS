# lodos-rootfs

Fast rootless tar.{gz,xz,zst} rootfs extractor for LodOS (CLI + Android JNI).
License: GPL-3.0-or-later.

## What

A Rust crate (`lodos-rootfs`) that extracts Linux rootfs tarballs
(`.tar.gz`, `.tar.xz`, `.tar.zst`) without root. It preserves directories,
regular files, Unix permissions, symlinks (verbatim targets) and mtimes;
materializes hardlinks via reflink-free copies; skips char/block/fifo device
nodes while counting them; and enforces strict path-traversal and
symlink-escape protection so writes never escape the destination.
Builds two artifacts:

- `lodos-rootfs` CLI: `usage: lodos-rootfs extract [--progress] <tarball> <dest>`
- `liblodos_rootfs.so` (cdylib) with JNI exports behind the `jni` feature
  (`org.lodos.app.setup.NativeRootfs.extract` and
  `org.lodos.app.ProbeActivity.extractRootfsNative`).

Public library API: `extract_tarball`, `extract_tarball_with_progress`,
`detect_format`, `ExtractSummary` (files/dirs/symlinks/hardlinks/skipped_dev/ms).

## Why

LodOS needs to unpack Debian rootfs tarballs into an app-writable directory on
Android (no root) and on the host, fast and safely: an untrusted tarball must
not be able to write outside the destination (`../`, absolute paths, symlink
and hardlink escapes are rejected), device nodes must not be materialized, and
the setup flow wants progress reporting during extraction.

## Build

```sh
cargo build --release --manifest-path native/lodos-rootfs/Cargo.toml --bin lodos-rootfs
```

For Android JNI use `scripts/build-rs.sh native/lodos-rootfs --features jni`
(as `scripts/stage-jnilibs.sh` does); the result is staged into the APK as
`jniLibs/arm64-v8a/liblodos_rootfs.so`.

## Test

```sh
cargo test --manifest-path native/lodos-rootfs/Cargo.toml
```

`tests/extract_tests.rs` covers tar.gz/tar.xz/tar.zst fixtures, permission and
mtime preservation, traversal/escape rejection (parent, absolute, symlink,
hardlink) and the progress callback. `scripts/ci-native.sh` runs this crate in
the host-only native test lane.

## Used by

- `scripts/make-rootfs-release.sh` — builds the CLI and verifies a Debian
  trixie rootfs extraction (`lodos-rootfs extract`).
- `scripts/stage-jnilibs.sh` — builds the JNI lib into the APK jniLibs.
- `scripts/ci-native.sh` — host CI test lane.
- Android app: `android/app/src/main/java/org/lodos/app/setup/HttpRootfsRepo.kt`
  (`NativeRootfs.extract`, loaded via `System.loadLibrary("lodos_rootfs")`)
  and `ProbeActivity.kt`.