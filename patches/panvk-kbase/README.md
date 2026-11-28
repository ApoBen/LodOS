# patches/panvk-kbase — PanVK glibc aarch64 (kbase) build, T177

Status: **BLOCKED — build does not configure; no kbase backend yet.** `scripts/build-panvk-kbase-glibc.sh` fails at meson configure.

## Upstream source (pinned)

- Repo: https://gitlab.freedesktop.org/mesa/mesa.git
- Commit: `5a07217f034b3e50d8c7c7794f97a2df1742613b` (Mesa 26.3.0-devel, 2026-09-18)
- License: Mesa upstream (MIT/X11 + Khronos portions); see Mesa `docs/license.rst` / `LICENSES/` after fetch.
- Clone: `third_party/src/panvk-kbase/` (gitignored).

## LodOS patches

None. This directory has no `*.patch` files yet; the build script applies every `patches/panvk-kbase/*.patch` in sorted order and fails on drift.

## Reuse scan (2026-11-28, `gh`)

- `theonuverse/panvk-kbase-termux` (MIT): repo contains only `LICENSE` and a README that says "Documentation incoming". No build scripts, no pinned Mesa, no patches. Nothing to reuse yet.
- `zenithblue-oss/panvk-kbase-android`: holds the kbase series (`patches/kbase-common/`, `patches/csf/007-gpu-queue-kbase.patch`, `patches/jm-v9/001-*`) plus `kbase_kmod.c`. Per the T177 task rule, its files are **not copied** (reference only). Its `LICENSES/README.md` says the tree is not uniformly MIT and that kbase UAPI headers are GPL-2.0 WITH Linux-syscall-note. Reuse needs a licensing decision first.
- Upstream Mesa 5a07217 has no kbase backend: `src/panfrost/lib/kmod/` contains only `panfrost_kmod.c`, `panthor_kmod.c` and `pan_kmod*`; `/dev/mali` does not occur in the tree.

## Build blocker (observed)

`meson setup` with `-Dvulkan-drivers=panfrost -Dllvm=disabled` fails:
`Feature llvm cannot be disabled: CLC requires LLVM` (`meson.build:1064`). Mesa's `with_driver_using_cl` includes `with_panfrost_vk`, so PanVK pulls in CLC. The PC rootfs has no LLVM (`build/pc-rootfs/usr/lib` has no llvm). Cross-LLVM for aarch64 and a native `mesa_clc` are both unprovisioned.

## Changes we made to Mesa

None yet.

## Next steps (to unblock)

1. Decide the kbase source: license clearance for `zenithblue-oss/panvk-kbase-android` patches, or an own-written backend. Then add `patches/panvk-kbase/NNNN-<slug>.patch` (one per change) with a "what / why / test / upstreamable" entry here.
2. Provision LLVM/CLC for the cross build (native `mesa_clc` + target libs), or pick a Mesa revision without the panfrost-CLC dependency.
3. Re-run `scripts/build-panvk-kbase-glibc.sh`; `orch/accept/T177.sh` then checks the aarch64 ELF, the `vk_icdGetInstanceProcAddr` export, and the `/dev/mali` / kbase strings.

Wayland/X11 platforms: left disabled (`-Dplatforms=`), same as `scripts/build-turnip-glibc.sh`. The target dev packages are not in the rootfs.

upstreamable: n/a (no LodOS changes to Mesa yet).
