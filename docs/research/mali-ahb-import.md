# Mali AHB -> GPU import for PanVK-kbase (glibc guest) + CLC build recipe (T180)

Read-only research, 2026-11-28. Pinned LodOS Mesa: 5a07217f (see patches/panvk-kbase/README.md).
Sources (gh api, HEAD at fetch time):
- https://github.com/zenithblue-oss/panvk-kbase-android @ cf70e02b918e1864cbcd746a7fefa57b96c673ce (Android, Mesa 26.3.0-devel + kbase series, G615/G720 tested)
- https://github.com/theonuverse/panvk-kbase-termux @ 29b0122a896dc75e4442cca5d60a1a90a8e05518 (README only: "Documentation incoming", no scripts)
- https://github.com/termux/termux-packages @ 6c15200c8281bd911df95be359cd91a4542c8346 (packages/mesa/build.sh)
- https://github.com/GameNative/mesa (.github/workflows/build-termux.yml: Termux/NDK wrapper build, `-Dllvm=disabled -Dvulkan-drivers=wrapper`, no CLC; not a panfrost CLC reference)
- Reuse scan (`gh search repos panvk kbase --sort updated`): faux123/panvk-faux123-driver-*, soulexit/panvk-*, FristOneRR/FristOneRR-Panvk-Driver, HicirTech/mesa-for-Dimensity. These ship binaries/zips; none found with a public build script that is more useful than the ones above (not inspected in depth).
- https://github.com/wonderkast02/panvk-g720-kbase-csf (branch android-candidate-beta-1.9.4): origin of the kbase kmod meson hooks cited in zenithblue patches 001/002; G720 kbase CSF reference.
- https://github.com/wmww/tawc (GPL-3.0): Android Wayland compositor + tawcroot, the proot alternative relevant to the guest side.
- Local: docs/research/reuse-2026-11.md, docs/research/mali-g720-vk.md, docs/research/ahb-dmabuf.md, patches/panvk-kbase/README.md.

## A zero-copy

Facts found:
1. zenithblue `patches/jm-v7-wip/0133-pan-kmod-kbase-dma-buf-BOs-from-gralloc-without-a-dm.patch`:
   kbase `KBASE_IOCTL_MEM_IMPORT` accepts a **gralloc dma-buf** (AHB BLOB) when no dma-heap/ION exists. The dma-buf is handle fd index 1 (fd0 = gralloc_extra, fd2 = metadata); fd0 returns ENOMEM.
   Import keeps its own dma-buf ref, so the AHB can be released after import.
2. zenithblue `patches/kbase-common/003-pan-kmod-backend-hooks.patch` + `files/.../kbase_kmod.c`: kbase backend lives in `src/panfrost/lib/kmod/kbase_kmod.c`, gated by `-Dpanfrost-kmds=...kbase` (001/002 patches). Upstream Mesa 5a07217 has no kbase backend (already noted in patches/panvk-kbase/README.md).
3. zenithblue `patches/android/008-ahb-dma-buf-finder.patch`: never assume `native_handle_t->data[0]` is the dma-buf; probe fds with GetMemoryFdPropertiesKHR(DMA_BUF).
4. theonuverse/panvk-kbase-termux: no code. Nothing to copy for A.
5. Our own probe (docs/research/ahb-dmabuf.md, POCO X7 Pro vendor driver): dma-buf fd export from Vulkan memory is NOT possible on the vendor driver (vkGetMemoryFdKHR returns fd=-1); AHB export/import works; dma-buf import works.
6. No existing port passes an fd from host to a glibc guest over a unix socket. The Winlator AHB code (`apps/panvk-launcher/app/src/main/cpp/winlator/ahb.c`, `memfdshim.c`) uses SysV-shm/AHB on the Android side, not kbase import.

Options ranked:
- A1 (preferred, unverified): host allocates AHB (BLOB, GPU_SAMPLED|COLOR_OUTPUT), guest imports its dma-buf fd via kbase `MEM_IMPORT` (same /dev/mali0, same kernel; ioctl pass-through through proot/tawcroot is UNVERIFIED). Pass fd via SCM_RIGHTS over unix socket. Needs proof that proot/guest uid can open /dev/mali0 and that `MEM_IMPORT` of a foreign dma-buf works from the guest process (0133 shows it works in-process, not cross-process).
- A2 (fallback, already proven pattern): memfd CPU-shared frames, host copies to AHB/ANativeWindow. Not zero-copy; limited by the 40 FPS wl_shm copy limit noted in reuse-2026-11.md.
- A3: guest-side kbase BO + export dma-buf: NOT available in any surveyed port (kbase export path absent from zenithblue patch set); do not plan on it.

Verdict A: A1 is the only zero-copy candidate; feasibility on paper from 0133 + kbase import, but cross-process kbase import is UNVERIFIED on device. A2 is the safe fallback. Next task candidate: T181 "kbase cross-process dma-buf import spike" — tools-only probe: host AHB -> SCM_RIGHTS -> guest MEM_IMPORT on the tablet/phone with org.lodos* uid, record result in docs/research/.

## B CLC build

Facts:
1. Termux (termux-packages packages/mesa/build.sh) builds CLC as a host step (TERMUX_PKG_HOSTBUILD=true): native x86_64 meson with `-Dinstall-mesa-clc=true -Dmesa-clc=enabled -Dplatforms= -Dllvm=enabled -Dgallium-rusticl=false -Dgallium-drivers= -Dvulkan-drivers= -Dglx=disabled`, then the target build uses `-Dmesa-clc=system`. It needs LLVM + libclc + SPIRV-LLVM-Translator in the host rootfs (Ubuntu packages).
2. Target Termux build: `-Dvulkan-drivers=swrast,virtio,freedreno` (no panfrost) — Termux does NOT ship a panfrost Vulkan build, so it is no reference for panvk. Only the CLC/host-tool mechanism transfers.
3. zenithblue CI/kbase patches do not change CLC; they build target-side with the Mesa defaults. No `precomp-compiler` override in their series that we could see.
4. theonuverse: no build flags published.
5. GameNative/mesa build-termux.yml: `-Dllvm=disabled -Dvulkan-drivers=wrapper` (wrapper ICD, not a panvk compile). Not a CLC reference.
6. LodOS already does this (scripts/build-panvk-kbase-glibc.sh L63-113, patches/panvk-kbase/README.md "Build (resolved)"): native LLVM 19 build of `mesa_clc`, `vtn_bindgen2`, `panfrost_compile`, then cross with `-Dmesa-clc=system -Dprecomp-compiler=system`.

Exact flags (x86_64 PC, matches our script):

Native (build machine, LLVM in rootfs):
```
meson setup build/panvk-kbase-clc-native src --buildtype=release \
  -Dvulkan-drivers= -Dgallium-drivers= -Dplatforms= -Dglx=disabled -Degl=disabled \
  -Dgbm=disabled -Dopengl=false -Dbuild-tests=false -Dvalgrind=disabled \
  -Dlmsensors=disabled -Dlibunwind=disabled -Dllvm=enabled -Dmesa-clc=enabled \
  -Dinstall-mesa-clc=true -Dspirv-tools=enabled -Dtools=panfrost
ninja -C build/panvk-kbase-clc-native src/compiler/clc/mesa_clc src/compiler/spirv/vtn_bindgen2 src/panfrost/clc/panfrost_compile
```
Cross (aarch64, PATH includes the native tool dirs):
```
meson setup build/panvk-kbase-glibc <src> --cross-file <aarch64.ini> \
  -Dvulkan-drivers=panfrost -Dgallium-drivers= -Dplatforms= \
  -Dmesa-clc=system -Dprecomp-compiler=system -Dglx=disabled -Degl=disabled -Dgbm=disabled -Dllvm=disabled \
  -Dopengl=false -Dbuild-tests=false -Dvalgrind=disabled -Dlmsensors=disabled \
  -Dlibunwind=disabled -Dexpat=enabled -Dzstd=enabled
```
`-Dprecomp-compiler=auto` fails in cross builds (mixes host panfrost_compiler with a build-machine exe), so `=system` is required.

Verdict B: the blocker is solved by host-precompiled CLC (`-Dmesa-clc=system`), not an older Mesa rev. LLVM is only needed on the PC, not in the cross target. Our current script is already correct; remaining work is the kbase backend (A1), not CLC. Next task candidate: T182 "wire kbase backend build: pin kbase-common patch series 001-003 onto 5a07217 and run build-panvk-kbase-glibc.sh + T177 accept"; licensing of zenithblue kbase UAPI headers (GPL-2.0 WITH Linux-syscall-note) must be cleared first (see patches/panvk-kbase/README.md).

## Open items
- No device test performed (read-only task).
- Licensing: zenithblue LICENSES/README.md states the tree is not uniformly MIT; nothing copied.
