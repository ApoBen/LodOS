# Shippable kbase backend for PanVK: license research (T182)

Read-only, 2026-11-28. Question: is there a kbase (`/dev/mali0`) backend for Mesa panfrost/panvk that LodOS can ship (MIT or GPL-3-compatible), covering G720/CSF?
Pinned LodOS Mesa: 5a07217f (26.3.0-devel), see `patches/panvk-kbase/README.md`. Blocker: `zenithblue-oss/panvk-kbase-android` has no top-level LICENSE (D30 / D31).

## Candidates

| repo@commit | license (verified) | last push | G720/CSF | kbase files | notes |
|---|---|---|---|---|---|
| github.com/JimVulkan/mali-panvk@58f2c55 (main) | MIT (LICENSE, Copyright 2026 JimVulkan); THIRD_PARTY_NOTICES lists only Apache/Zlib/BSD extras | 2026-11-04 | yes: `src/panfrost/perf/database/hardwarelayout/Mali-G720.xml`, `src/panfrost/vulkan/csf/`, `ci/panfrost-g720-*.txt` | `src/panfrost/lib/kmod/kbase_kmod.c`, `kbase_kmod.h` (SPDX MIT, 4029 lines; no `#include` of GPL headers, defines its own kbase ioctl structs) | **recommended**: Mesa 27.0.0-devel subset, same kbase code as the next two rows |
| github.com/leo-snczki/mali-panvk@58f2c55 | MIT (mirror of the row above, same commit) | 2026-11-08 | yes (same tree) | same paths | mirror only, pin the origin instead |
| github.com/HicirTech/mesa-for-Dimensity@529f759 (branch panvk-9300) | MIT (LICENSE, Copyright 2026 JimVulkan) | 2026-11-16 | yes, targets Immortalis-G720 MC12 (Dimensity 9300+); README says kbase code is imported from JimVulkan/mali-panvk@58f2c55 | `src/panfrost/lib/kmod/kbase_kmod.c`, `kbase_kmod.h` (identical to JimVulkan) | good second source for G720 runtime fixes (commit 529f759 "panvk: start vertex work after earlier compute work", kbase DATA_INVALID_FAULT fix) |
| github.com/zenithblue-oss/panvk-kbase-android@cf70e02 | **no LICENSE at root**; `LICENSES/` mixes MIT (scaffolding, kbase_kmod.c SPDX MIT) with GPL-2.0 WITH Linux-syscall-note (vendored UAPI headers) | 2026-11-20 | yes (G615/G720 tested per README) | `patches/kbase-common/files/src/panfrost/lib/kmod/kbase_uapi.h`, `kbase_csf_uapi.h`, `include/drm-uapi/mali_kbase_ioctl.h` (GPL-2.0 WITH syscall-note), `kbase_kmod.c` (SPDX MIT) | blocked for shipping: no top-level grant, GPL UAPI headers vendored in the tree (see syscall-note section) |
| github.com/nangitagamer777-art/PanVK-kbase@3da6b34 | MIT (LICENSE, Copyright 2026 Noin Haxel) | 2026-08-20 | not established; `experimental/` has LD_PRELOAD-style `libkbase_*_fix.c` shims | `mesa_src/lib/kmod/kbase_kmod.c`, `mesa_src/lib/mesa_kmod/kbase_kmod.{c,h}` (no SPDX line in kbase_kmod.c) | not recommended: shim-based experiments, Mesa 26.2-rc2 base, provenance unclear |
| github.com/FristOneRR/FristOneRR-Panvk-Driver@e62405d | MIT (LICENSE) | 2026-11-02 | Mali-G57 only | none in tree (root = LICENSE, README, .github) | no source to use |
| github.com/theonuverse/panvk-kbase-termux@29b0122 | MIT | 2026-11-16 | n/a | none (docs only, "Documentation incoming") | docs only, no code |
| gitlab.freedesktop.org/panfrost/mali_kbase | not checked in detail; archived project | archived | n/a | kernel-side driver fork, not a Mesa userspace backend | not a userspace candidate |

Mesa upstream: gitlab.freedesktop.org/mesa/mesa @ 5a07217f has no kbase backend (`src/panfrost/lib/kmod/` = panfrost_kmod, panthor_kmod, pan_kmod*).

## Icecream95 lead

Not found. `gitlab.freedesktop.org/api/v4/.../merge_requests?search=kbase` on mesa/mesa returns only unrelated merged MRs (util/tc, panvk/csf TLS, vulkan pNext). A web search for an icecream95 kbase backend found Panfrost history (2019 DRM backend by Tomeu Vizoso, icecream95's 2020 Collabora-reported features: 16-bit depth, dual-source blending, framebuffer fetch) but no kbase backend. Icecream95's name is not attached to any kbase code we could find. Dropped as a lead.

## UAPI header license (the syscall-note question)

- `mali_kbase_ioctl.h`, `kbase_uapi.h`, `kbase_csf_uapi.h`, `mali_base_kernel.h`, `mali_kbase_csf_registers.h` (zenithblue NOTICE.md section 3) are `GPL-2.0 WITH Linux-syscall-note`. Copyright ARM Limited.
- The Linux-syscall-note exception (`LICENSES/Linux-syscall-note.txt` in zenithblue) says that programs using the kernel ABI through these headers (ioctl, syscalls) are not derivative works of the kernel, so they need not be GPL. This covers userspace that merely includes the UAPI definitions.
- It does NOT relicense the headers. Copies of those files shipped in an APK must keep their GPL-2.0 notice and text. The headers stay GPL-2.0, so the APK would carry GPL-2.0-licensed files next to a GPL-3.0-or-later program. Our analysis: that is acceptable under the syscall-note, but it needs a legal read before release (not legal advice).
- Practical answer: shipping is not blocked by the headers alone. The blocker for zenithblue is the missing top-level grant for the rest of the tree plus vendored GPL files. JimVulkan/mali-panvk avoids the question entirely: `kbase_kmod.c` declares its own kbase ioctl structs and ioctl numbers and includes only Mesa-style MIT headers (`drm-uapi/drm.h` and `drm-uapi/panthor_drm.h` are `SPDX: MIT`, panthor header © Collabora 2023). No GPL header is compiled in.
- Provenance caveat: JimVulkan's `kbase_kmod.c` comments say core_req values were "captured while [the vendor driver] rendered a triangle", i.e. observed ABI, not copied from a GPL header. ABI facts (ioctl numbers, struct layouts) are generally treated as interoperability facts; still, the file should get a legal read before release, and it must not be replaced by copied GPL header text.
- Caution: `kbase_kmod.c` in JimVulkan/HicirTech/leo carries the header "Copyright 2026 XclipseTools" while the repo LICENSE says JimVulkan. Keep the per-file notice as-is and record both names in THIRD_PARTY.md.

## Verdict

Recommended source for a shippable build: **github.com/JimVulkan/mali-panvk @ 58f2c55854bd48b18df756edb11f187af9cd2fde** (MIT, G720/CSF, kbase backend `src/panfrost/lib/kmod/kbase_kmod.c` under MIT, no GPL headers compiled in). Cross-check fixes against github.com/HicirTech/mesa-for-Dimensity @ 529f75993a138ad8318873a801ed4c15528b52df (MIT, same kbase file, G720 runtime work).

Do not use zenithblue-oss/panvk-kbase-android in any APK until it has a top-level LICENSE and the GPL UAPI headers are cleared. Keep it as a reference (D31 local-only build of T181 stays valid).

Limits: JimVulkan's tree is Mesa 27.0.0-devel; LodOS pins Mesa 26.3.0-devel (5a07217f). Porting the kbase series (kbase_kmod.c + kbase_kmod.h + meson hooks + panvk csf changes) to 5a07217f is needed. No device test was run (read-only task).

## Next task

T183-candidate "kbase shippable port: JimVulkan@58f2c55 onto Mesa 5a07217f":
1. `git clone` JimVulkan/mali-panvk@58f2c55 into `third_party/src/mali-panvk-ref/` (gitignored). Record URL, commit, MIT in THIRD_PARTY.md.
2. Diff `src/panfrost/lib/kmod/` and `src/panfrost/vulkan/csf/` against Mesa 5a07217f. Write only the kbase-related hunks to `patches/panvk-kbase/NNNN-kbase-kmod.patch` (format-patch style), one patch per logical change.
3. Add the meson hook for `-Dpanfrost-kmds=...kbase` (or equivalent) in `src/panfrost/lib/kmod/meson.build`, as in zenithblue 001/002, but written against our 5a07217f tree.
4. Update `patches/panvk-kbase/README.md` (upstream URL, pinned commit, per patch: what/why/test/upstreamable) and `scripts/check-patches.sh`.
5. Build with `scripts/build-panvk-kbase-glibc.sh`; `orch/accept/T177.sh` must find the `/dev/mali` string and the kbase symbols.
6. Legal: ask the user to approve shipping `kbase_kmod.c` (MIT, XclipseTools/JimVulkan header) with per-file notices; confirm no GPL UAPI headers are copied (grep `mali_kbase_ioctl.h` / `kbase_uapi.h` must be absent from `patches/` and the APK).
7. Phone (T171) runs stay local-only until step 6 is approved.

## T184 build

Source: `github.com/JimVulkan/mali-panvk` @ `58f2c55854bd48b18df756edb11f187af9cd2fde` (MIT, Mesa 27.0.0-devel tree), built directly, no port onto Mesa 26.3. kbase is always compiled in (`src/panfrost/lib/kmod/kbase_kmod.c` is in the base `meson.build`; there is no `panfrost-kmds` option in this tree; `pan_kmod_dev_create` recognises `/dev/mali*` and uses kbase).

- Script: `scripts/build-panvk-jim-glibc.sh` (idempotent; native CLC stage in `build/panvk-jim-clc-native`, cross stage in `build/panvk-jim-glibc-meson`).
- Flags: `-Dvulkan-drivers=panfrost -Dgallium-drivers= -Dplatforms= -Dmesa-clc=system -Dprecomp-compiler=system -Dllvm=disabled -Dexpat=enabled -Dzstd=enabled -Dbuildtype=release`, cross file `scripts/cross/aarch64-linux-gnu.ini`. Native stage: `-Dmesa-clc=enabled -Dprecomp-compiler=enabled -Dllvm=enabled -Dvulkan-drivers=panfrost -Dtools=` (no `-Dtools=panfrost`: that subdir does not exist in this tree).
- Output: `build/panvk-jim-glibc/libvulkan_panfrost.so` (ARM aarch64, 22.9 MB, NEEDED: libdrm, libz, libzstd, libexpat, libstdc++, libm, libgcc_s, libc.so.6) and `panfrost_icd.aarch64.json` (library_path `/usr/lib/aarch64-linux-gnu/lodos/libvulkan_panfrost.so`).
- Checks: `strings` contains `/dev/mali0` and `/dev/mali`, kbase strings (115 lines matching kbase), `Mali-G720` / `G720` model names; `pan_model.c` maps `PAN_PROD_ID(12, 8, 0)` to G720 (arch 12). `vk_icdGetInstanceProcAddr` exported.
- Patched: nothing. Upstream tree is pristine (`git reset --hard` to the pin on each prepare). No `patches/mali-panvk/` yet.
- Not run on a device (T171 decides at runtime).

## kbase_kmod provenance (T188)

Read-only, 2026-11-28. Source: `third_party/src/mali-panvk` @ 58f2c55 (JimVulkan), files `src/panfrost/lib/kmod/kbase_kmod.{c,h}`. No build.

- `KMOD_LINES=2987` (`wc -l kbase_kmod.c`; `kbase_kmod.h` is short, header only)
- `KMOD_HEADER=` kbase_kmod.c: `Copyright 2026 XclipseTools` / `SPDX-License-Identifier: MIT`; kbase_kmod.h: `Copyright 2026 XclipseTools` / `SPDX-License-Identifier: MIT` (same two lines in both files, inside `/* ... */`)
- `KMOD_INCLUDES=` kbase_kmod.c: `errno.h`, `fcntl.h`, `stdlib.h`, `string.h`, `assert.h`, `poll.h`, `sys/ioctl.h`, `sys/mman.h`, `unistd.h`, `pthread.h`, `time.h`, `drm-uapi/drm.h`, `drm-uapi/panthor_drm.h`, `util/macros.h`, `util/os_mman.h`, `util/u_atomic.h`, `util/u_debug.h`, `util/u_sync_provider.h`, `pan_kmod_backend.h`, `kbase_kmod.h`, `util/bitscan.h`, `util/list.h`; kbase_kmod.h: `stdbool.h`, `stdint.h`
- `GPL_HEADERS=none`. The only non-libc includes are Mesa-internal `util/*`, `pan_kmod_backend.h`, and `drm-uapi/drm.h` / `drm-uapi/panthor_drm.h`. `drm.h` carries an MIT permission notice in its header; `panthor_drm.h` is `SPDX-License-Identifier: MIT`. No Linux kernel or ARM mali_kbase UAPI header is included or vendored in these two files.
- `IOCTL_DEFS=` own definitions, not copied headers. The file defines `KBASE_IOCTL_TYPE 0x80` and its own structs (`struct kbase_ioctl_version_check`, `struct kbase_ioctl_get_gpuprops`, `struct kbase_ioctl_mem_jit_init`, ...), with numbers built by `_IOWR`/`_IOW` in-file (e.g. `KBASE_IOCTL_MEM_ALLOC` = `_IOWR(KBASE_IOCTL_TYPE, 5, union kbase_ioctl_mem_alloc)`, `KBASE_IOCTL_MEM_EXEC_INIT` = `_IOW(KBASE_IOCTL_TYPE, 38, ...)`, `KBASE_IOCTL_CSF_VERSION_CHECK` = nr 52). Its own comments say the layouts were recovered by recording the vendor driver's ioctl traffic (LD_PRELOAD spy, payload diffs), not from headers ("ARM's are not in this tree"). The comments also say that "three names in the public tables were WRONG for this DDK". This is observed ABI, not header text. Nothing in the file quotes ARM header text. The only ARM-kernel references are file names in comments (e.g. `mali_kbase_softjobs.c`).
- `UPSTREAM_MESA=` no. Mesa main (gitlab.freedesktop.org/mesa/mesa, `main`, via the public gitlab API tree listing) has `src/panfrost/lib/kmod/` = `virtio/`, `meson.build`, `pan_kmod.{c,h}`, `pan_kmod_backend.h`, `panfrost_kmod.{c,h}`, `panthor_kmod.{c,h}`. No kbase file. `gh search code 'kbase_kmod'` returns only forks (JimVulkan/mali-panvk, zenithblue-oss/panvk-kbase-android, Pocketward/pd2-launcher-android, nangitagamer777-art/PanVK-kbase, FristOneRR-Admin/FristOneRR-Panvk-Source, wonderkast02/panvk-g720-kbase-csf). None is under mesa/mesa. The gitlab blob search endpoint returned 401 (unauthenticated), so that search was not done.
- Repo LICENSE, quoted in full: `MIT License` / `Copyright (c) 2026 JimVulkan` / `Copyright (c) The Mesa 3D Graphics Library authors, as listed in each source file` / standard MIT permission text. No extra terms. The file does not add terms. THIRD_PARTY_NOTICES.md says "Every file keeps the license stated in its header, and most are MIT (`LICENSE`)". android/NOTICE.txt lists `Copyright 2026 JimVulkan (the kbase port and the Mali changes)` / `License: MIT`.
- Name mismatch: the per-file header says `XclipseTools`; LICENSE and NOTICE say `JimVulkan`. Both names must be recorded (see THIRD_PARTY.md). The mismatch is the reason for the verdict below.
- `VERDICT=ask-author` The file is MIT with no GPL header compiled in, but its header copyright (XclipseTools) differs from the repo grant (JimVulkan), and it describes itself as an interop backend for ARM's proprietary kbase, built from recordings of the vendor driver. The author must confirm who holds the copyright and that the MIT grant covers this file before the user OKs shipping.
- Still open for the user: a legal read of the observed-ABI method (clean-room interop vs. copying). Not legal advice.
- T190 opt-in bundling: `-Plodos.panvkDir=<dir>` (default unset = no driver in the APK) bundles only `libvulkan_panfrost.so` + its ICD json from the JimVulkan MIT build (D32); keep the per-file XclipseTools/JimVulkan notices in THIRD_PARTY.md. The VERDICT above still applies: do not ship a release APK with the bundle until the author confirms.
