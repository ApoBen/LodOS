# Stardew Valley (Linux x86_64) on ARM64 guest — research (Gemini Pro web, 2026-11-28, unverified)
- box64 (not FEX) inside proot. Env to start from:
  BOX64_DYNAREC_SAFEFLAGS=1 BOX64_DYNAREC_FASTROUND=0 BOX64_DYNAREC_BIGBLOCK=1 BOX64_DYNAREC_STRONGMEM=1
  MESA_LOADER_DRIVER_OVERRIDE=zink GALLIUM_DRIVER=zink  (fallback test: MESA_GL_VERSION_OVERRIDE=3.3)
- Keep SDL2 + OpenAL as native arm64 (box64 wrapped libs); .NET CoreCLR (libcoreclr/libhostfxr) is emulated.
- Known crash: CoreCLR loads liblttng-ust tracepoint provider -> set DOTNET_EnableDiagnostics=0 (or install x86_64 liblttng-ust).
- proot: enough /dev/shm tmpfs; ptrace/seccomp settings matter for signals/TLS.
- Expect 30-60 fps 1080p on Dimensity 8400 class once shader cache warms; loading is slow under proot.
- /dev/mali0: untrusted_app normally has gpu_device access (vendor driver uses it); proot runs in same SELinux domain -> PanVK-kbase should open it; ioctl allowlists/kbase version per vendor kernel are the risk (verify in T171).
- Display: keep AHardwareBuffer + ASurfaceTransaction (API 29+) on the NDK/app side; guest passes buffers via IPC; if no dma-buf import, do one GPU blit into AHB swapchain (no CPU copy). Reuse: Xtr126/wlroots-android-bridge, wmww/tawc (see zero-copy-display.md).
