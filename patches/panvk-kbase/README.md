# patches/panvk-kbase — PanVK glibc aarch64 (kbase) build, T177

Status: **PARTIAL — glibc aarch64 PanVK builds (no kbase backend yet).** `scripts/build-panvk-kbase-glibc.sh` produces `build/panvk-kbase-glibc/libvulkan_panfrost.so` (ARM aarch64 ELF, exports `vk_icdGetInstanceProcAddr`) and `panfrost_icd.aarch64.json`. `orch/accept/T177.sh` still FAILS on the kbase check (`/dev/mali` string absent).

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

## Build (resolved, 2026-11-28)

- Blocker was `CLC requires LLVM` (PanVK ⇒ `with_driver_using_cl`). Fix, no Mesa source change:
  1. Native (x86_64, in rootfs) build dir `build/panvk-kbase-clc-native`: LLVM 19 + SPIRV-LLVM-Translator + clang headers from Debian; builds `mesa_clc`, `vtn_bindgen2`, `panfrost_compile` (`-Dtools=panfrost`).
  2. Cross build uses them: `-Dmesa-clc=system -Dprecomp-compiler=system` (PATH=native tool dirs). Cross build does not link LLVM.
- Mesa's `precomp-compiler=auto` mixes host `panfrost_compiler` with a build-machine exe in cross builds → configure error; `=system` avoids it.

## Changes we made to Mesa

None yet.

## Next steps (to unblock)

0. (done) LLVM/CLC provisioning, see "Build (resolved)".
1. Decide the kbase source: license clearance for `zenithblue-oss/panvk-kbase-android` patches, or an own-written backend. Then add `patches/panvk-kbase/NNNN-<slug>.patch` (one per change) with a "what / why / test / upstreamable" entry here.
2. (done)
3. Re-run `scripts/build-panvk-kbase-glibc.sh`; `orch/accept/T177.sh` then checks the aarch64 ELF, the `vk_icdGetInstanceProcAddr` export, and the `/dev/mali` / kbase strings.

Wayland/X11 platforms: left disabled (`-Dplatforms=`), same as `scripts/build-turnip-glibc.sh`. The target dev packages are not in the rootfs.

upstreamable: n/a (no LodOS changes to Mesa yet).
