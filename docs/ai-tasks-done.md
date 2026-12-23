# ai.md finished TASKS lines (moved 2026-12-23, order as it was there)

[x] T576 HEAD build fix: restore 101 files deleted by 51a2a108 (codex, gradle, deps none) -> unblocks Steam phone tasks
[x] T657 GÜVENLİK: mikrofon sürekli açık — sadece bir Linux uygulaması gerçekten kayıt yaparken aç; LodOS Ayarlar + ilk kurulumda 'Mikrofon' seçeneği (varsayılan kapalı)
[x] T577 shellcheck -S warning batch A (6 pc/fetch/build scripts, free local); [x] T578 batch B (7 scripts, free local). Remaining shellcheck warnings = phone-*.sh (13) -> later after phone tasks
[x] T000 orchestration (claude, 2026-11-26)
[x] T001 toolchain: ndk r30 (30.0.16248370), cmake 4.1.2, orch/env.sh
[x] T002 app skeleton org.lodos.app (AGP8.9.3/Gradle8.11.1/Kt2.1.21); user did 1st install manually, adb updates OK
[x] T003 S1 research -> docs/research/S1-gpu-bridge.md (IPC bridge, vk.xml codegen, reuse bionic-vulkan-wrapper host layer)
[x] T004 vkprobe mali -> docs/research/mali-g720-vk.{json,md}: no BCn/robustness2/clip-cull/multiViewport/fp64
[x] T005 scripts/fetch-rootfs.sh lxc trixie arm64 (13.7) + docker fallback
[x] T006 proot (termux c0b2d098+talloc static, NDK r30) runs -0 on phone
[x] T007 proot+debian trixie on phone: scripts/phone-rootfs.sh, phone-run.sh (xz->gz recompress)
[x] T008 rust 1.97.1+cargo-ndk 4.1.2, native/hello-rs, scripts/build-rs.sh
[x] T009 tools/ahbprobe: AHB alloc ok, Vk AHB import zero-copy ok, dma_heap/system ok, DMA_BUF import-only, sync_fd ok -> docs/research/ahb-dmabuf.md
[x] T010 bionic-vulkan-wrapper NDK r30 build (patch 0001) + BC1 GPU decode ok on Mali; deps libcutils(non-NDK), exports all
[x] T011 scripts/guest-setup.sh: apt/dpkg/dns ok, /dev/shm bind, sysvipc emulated ok
[x] T012 vk-bridge codegen v0: gen.py 10 cmds roundtrip ok (gaps: pNext, handle map, reply/out dir, bounds)
[x] T013 native/lodos-wl smithay 0.7 on phone, guest wayland-info ok; shell uid path-socket EACCES -> abstract @lodos-*
[x] T014 vk-layer: libcutils dropped (NDK prop shim), exports=3 vk_icd*, 9.5MB
[x] T015 transport v0: memfd SPSC ring+futex, SEQPACKET SCM_RIGHTS; phone 1.8GB/s, p50 0.39us (spin-dependent; futex path slow ~113us)
[x] T016 S3: phosh/phoc in guest; headless phoc+phosh alive via native/unix2abstract LD_PRELOAD; elogind conflicts systemd (dbus-user-session)
[x] T017 app-uid: jniLibs exec ok, proot -0 ok, path AF_UNIX bind in filesDir ok (R13 shell-only)
[x] T018 vk-bridge e2e v0: rpcgen, handle table, Mali e2e; p50 3-5us
[x] T019 glibc client in proot -> bionic server OK (R1 boundary proven; no proot overhead on spin path)
[x] T020 app-uid rootfs ok (same proot flags, +INTERNET perm); dma_heap open+alloc ok at app uid; cold extract 199s (slow)
[x] T021 S3 init: sysvinit+elogind, system bus+login1 ok, phosh login1-warn=0; no sessions (cgroup ro), Inhibit FileNotFound
[x] T022 S2 v0: lodos-wl JNI->SurfaceView, wl_shm green ok; CPU copy 512² ~1.5-2ms, 60fps vsync
[x] T023 S1 guest ICD v0: vulkaninfo --summary shows Mali-G720 (35 cmds, 119 calls); GDPA cmds missing
[x] T024 S4 box64 0.3.4 in proot: hello/bash ok, bench native 216ms vs box64 801ms (BOX64_LOG>=1 breaks wide stdout)
[x] T026 P1 native rootfs extract via JNI lodos-rootfs at app uid: 199s -> 1.95s cold; apt+hello ok, total 37s (codex)
[x] T027 S1 v1: guest compute+triangle via bridge on phone OK (92 calls); a6 fixed T023 staging (.inc) (codex)
[x] T028 S2 v1: app-uid guest weston-simple-shm -> DisplayActivity on phone, 120f ~50fps, PNG docs/screens/T028-phone-guest-display.png (codex)
[x] T029 S1 ICD 92 cmds, memfd-shadow mapped mem, PC-host compute e2e via ICD on Intel Arc OK
[x] T030 P1 wizard skeleton: SetupStateMachine+RootfsInstaller(fake repo)+SetupActivity, 11 JVM tests
[x] T031 D3 native/lodos-init (init+systemctl shim, 14 cargo tests); bionic build only -> guest needs musl/gnu target
[x] T032 S1 ICD 135 cmds, PC-host offscreen triangle via ICD on Intel OK (gaps: void* ptrs, WSI/AHB fd cmds, batching)
[x] T033 native/lodos-rootfs: gz/xz/zst, traversal guards, JNI .so 799K, 9 tests; PC gz 1.1s/xz 2.9s
[x] T034 lodos-wl headless feature: RGBA fb + PPM dump (SIGUSR1/DUMP_AFTER), seat ptr/touch/kbd inject, 4 tests
[x] T035 ICD 264 cmds (VK1.0-1.3+zink exts, ext_memory_fd), zink GL4.6 triangle on Intel via ICD; 370 GDPA misses (WSI, sync fd, VK1.4)
[x] T036 PC x86_64 trixie guest: static x86_64 proot, scripts/pc-guest.sh, phoc/phosh/foot installed (claude-impl)
[x] T037 phoc 0.46 pixman nested on lodos-wl headless 720x1600 + foot, docs/screens/T037-phoc-foot.png; +xdg-decoration stub, phoc.ini mode pin (claude-impl)
[x] T038 phosh lockscreen nested on PC (dbus+stock elogind), docs/screens/T038-phosh.png = FIRST DESKTOP (claude-impl)
[x] T039 lodos-init static musl x86_64/aarch64 (rust-lld, crt-static), 16 tests; aarch64 not exec-tested (claude-impl)
[x] T040 bugreport core+collector+own FileProvider, redaction, 7 JVM tests; ISSUE_REPO_URL placeholder; menu only via SetupActivity button (claude-impl)
[x] T041 sync fd sem/fence via SCM_RIGHTS, map_memory2, *2 cmds; GDPA misses 370->354; host_syncfd OK on Arc (claude-impl)
[x] T042 lodos-wl ctl socket + tools/wlctl.py inject; phosh unlock(pam_permit)->grid->foot tap+type, 3 PNGs verified (claude-impl)
[x] T043 phosh lockscreen on PHONE (aarch64 guest, lodos-wl headless bionic, abstract sock) PNG verified, ready 1.13s (codex)
[x] T044 lite/ pkg: tier classify+profile+guest env/gsettings, 9 JVM tests; not wired to launch (claude-impl)
[x] T045 PC guest via lodos-init PID1 -> phosh lockscreen PNG, clean reverse stop (scripts/pc-guest-init.sh) (claude-impl)
[x] T046 P1 GuestLaunch.kt argv/env/binds, 14 JVM tests, ProbeActivity uses it; not phone-tested (claude-impl)
[x] T047 ICD guest WSI (wl_shm readback, sync present, no resize), vkcube 120f on lodos-wl PNG verified (claude-impl)
[x] T048 session/ pkg + GuestSessionService FGS, 16+1 JVM tests; no UI caller, SIGTERM->lodos-init unverified (claude-impl)
[x] T049 native/lodos-audio (wav+AAudio backend, 6 tests); guest pulse module-pipe-sink->socat->host sock, 440Hz PASS (claude-impl)
[x] T050 phosh app smoke foot/text-editor/calculator PNGs (calc 6x7=42 verified), ctl toplevels, wlrctl close (claude-impl)
[x] T051 zink GL eglgears on lodos-wl via ICD WSI (Arc), 120f PNG verified; needs dmabuf feedback+render node -> phone needs custom mesa (codex)
[x] T052 session UI Start/Stop + POST_NOTIFICATIONS + SessionUiModel, 6 JVM tests (codex)
[x] T053 lite mode wired into GuestLaunch (env + gsettings bind), 5 JVM tests (codex)
[x] T054 audio in APK: lodos-audio staged, AudioBridge in FGS, guest pulse cfg, 4 JVM tests; phone playback untested (codex)
[x] T055 S1-alt Venus: virgl NDK build stops at epoxy; bridge offscreen proxy 6.2 runs/s; verdict: do not adopt vtest now (D23) (codex)
[x] T056 S1-alt in-process wrapper: verdict reject (bionic/glibc dlopen boundary), bridge proxy ~8.5-9 runs/s (codex)
[x] T057 P1 "Linux Terminal" 2nd launcher icon: TerminalActivity (termux libs) -> guest bash PTY, phone smoke Debian 13.7 PNG (codex)
[x] T058 vkCmd* batching per cmdbuf (flush at End), VKB_NO_BATCH fallback; Arc 120 vs 129 calls; blocked was accept regex bug (reviewer fixed+reran) (codex)
[x] T059 static musl lodos-audio-relay replaces socat on PC (R24 PC-side); APK side -> T061 (codex)
[x] T060 P1 HttpRootfsRepo (resume/sha256/JNI extract) in SetupActivity, JVM tests; manifest URL/sha = placeholders until rootfs published (codex)
[x] T061 audio relay staged in APK (liblodos_audio_relay.so), audio-start.sh prefers relay, socat fallback (codex)
[x] T062 docs/research/S4-wine.md: ARM64EC+FEX long-term, box64+x86_64 wine fallback; DXVK needs > Mali ICD features (codex)
[x] T063 ICD GDPA misses 354->249 (373 cmds bridged, 24 stubs), Arc zink+syncfd OK (codex)
[x] T064 P1 /sdcard: StorageAccess API-aware grant, guest bind gated on grant, 5 JVM tests (codex)
[x] T065 PC Xwayland xterm under phosh, PNG verified (DISPLAY from session, lazy Xwayland) (codex)
[x] T066 P1 input: DisplayActivity touch/key -> JNI -> seat, 11 cargo + JVM tests; phone untested (codex)
[x] T067 R25 mesa kopper/zink wayland w/o render node: patch + eglgears PNG on Arc; blocked was harness SwiftShader fallback (reviewer fixed) (codex)
[x] T068 lodos-fg v0 FSR1 EASU+RCAS on Arc: grad energy 0.017 vs bilinear 0.007, PNG (codex)
[x] T069 lodos-fg v1a: caps hook + D24 LODOS_FG_OUTPUT, app extent 752x423 on Arc (codex)
[x] T071 lodos-fg v1b: proxy swapchain blit + LODOS_FG_DUMP PNG 752x423->1280x720 on Arc (blocked was accept stderr bug, reviewer fixed) (codex)
[x] T078 lodos-fg v1c: FSR1 at present via layer, embedded SPIR-V; energy fsr 2.62 vs blit 2.26 on Arc (codex)
[x] T070 P1 SettingsActivity lite+fg preset -> GuestLaunch env, 6 JVM tests (codex)
[x] T072 P1 onboarding: phantom killer/battery/HyperOS guide, 8 JVM tests (codex)
[x] T073 PC GPU desktop: NEGATIVE — wlroots 0.18 nested refuses gles2/vulkan ("no DRM FD"), phoc stays pixman; zink EGL probe on Arc ok; phosh PNG -> follow-up T089 (codex)
[x] T074 P1 DesktopLaunchPlan + DisplayActivity client=session, 6 JVM tests (codex)
[x] T075 P2 data/compat/presets.json 5 presets + license table (Winlator LGPL/MIT, GameNative GPL3, box64 MIT) (codex)
[x] T076 P2 CompatPresets.kt loader + env merge, 8 JVM tests, asset in APK (codex)
[x] T077 P1 scripts/make-rootfs-release.sh deterministic (2 runs same sha), manifest+size, extract 1.06s (codex)
[x] T079 P1 manifest size -> free-space check + progress fallback, 6 JVM tests (codex)
[x] T080 P3 docs/research/P3-lodos-fg-framegen.md: MV-less FG design, 5-step split; Mali timings unmeasured (codex)
[x] T081 FG step2 CPU block-matcher flow ref, 4 synthetic cases PASS (codex)
[x] T082 P3 GameProfile store+env merge, 8 JVM tests; not wired (codex)
[x] T083 FG step3 CPU midpoint warp/blend: psnr a103 b52 c32 d16 (d=occlusion, blend parity) (codex)
[x] T084 P3 GameLaunch exe->profile->GuestLaunch env, 6 JVM (codex)
[x] T085 FG step2b GPU flow on Arc: 0% vec mismatch vs CPU, ~2.9ms (luma/pyramid still CPU) (codex)
[x] T086 FG step4 GPU midpoint: psnr>=99 vs CPU all 4 cases, ~0.14ms on Arc (codex)
[x] T087 P1 phone audio: guest pulse -> lodos-audio -> AAudio, track active uid app, ~600KB PCM, no leftovers (codex)
[x] T088 P1 LaunchRouter onboarding/setup/desktop + menu, 5 JVM (codex)
[x] T090 wlroots LODOS_WLR_NODRM patch (surfaceless EGL + glReadPixels->shm), built w/ backends=[] xwayland off -> ABI gap (codex)
[x] T092 P1 bugreport guest log tails + redacted launch env, 4 JVM; native daemon logs not yet under filesDir/logs (codex)
[x] T094 P1 phone input E2E: touch+key LODOS_INPUT_RX on phone (codex)
[x] T095 bvw README what/why/test/upstreamable (codex)
[x] T096 patched wlroots full ABI (drm,libinput,xwayland), 327 phoc wlr_* imports exported (codex)
[x] T098 FG 4a-1: D copy present AFTER R, gray R32 D32 R40 (codex)
[x] T099 FG 4a-2b FRAMEGEN=3 blend: gray R32 M36 R40 midpoint PASS (a9, cur sampled view fix) (codex)
[x] T100 lite rootfs 76.5MB vs 138.7MB (0.552), deterministic; blocked only by my accept SIGPIPE bug (fixed) (codex)
[x] T101 FG 4a-2a: FRAMEGEN=2 M copy presented BEFORE R (verified in code), gray R32 M40 R40 (codex)
[x] T102 P1 selectManifestKey <arch>-lite when lite, 4 JVM (codex)
[x] T103 P1 phone in-app phoc+phosh as app uid (debug service harness), live stddev 11.1, clean stop; found SetupActivity manifest crash (codex)
[x] T104 FG step2c luma+pyramid on GPU, maxdiff 0 vs CPU, GPU-resident between stages (codex)
[x] T105 lodos-fg cmake install + installed manifest + README env table (codex)
[x] T106 FG prev capture: FRAMEGEN=4 M==R9 gray 32 (codex)
[x] T107 scripts/check-patches.sh linter + GEMINI.md rule, existing patches pass (codex)
[x] T108 P1 parseSpec Result + SetupActivity retry error UI, 5 JVM (codex)
[x] T109 LODOS_FG_STATS GPU timestamps: Arc fsr ~0.29ms insert ~0.05ms (codex)
[x] T111 phoc segv bt: fault in icd_apply_desc_template (mesa zink stack) -> T097 a9 fix
[x] T112 FG move scene: a6 FSR blit src=real_extent fixed R-black; a7 harness regression reverted + accept scale bug fixed by reviewer; R9->R11 15.9px PASS (codex)
[x] T114 P1 bug report .log.1 + Redactor, 6 JVM (codex)
[x] T115 vk-bridge desc-template registry ASan 4x1000 threads test (codex)
[x] T113 DaemonLogs rotated filesDir/logs, 4 JVM ok
[x] T117 P1 issue URL -> github.com/ApoBen/LodOS + 7000-char cap, 4 JVM (codex)
[x] T118 GDPA misses 249->56 (+194 cmds_icd names), syncfd+zink triangle+desc-template PASS on Arc (codex)
[x] T119 host_mapsync modes a-e x inv0/1 all ok on Arc -> bridge sync NOT T097 cause (R46 closed) (codex)
[x] T120 pixman control nonzero; GLES testclear red read back ok, fbo complete -> readback ok, scene render is the zero source (codex)
[x] T121 GameProfile sharpness/upscale/frameGen -> LODOS_FG_* env, 6 JVM (codex)
[x] T122 fg_flow.c module: move mode 16,0 moving=6/264, gray 0, no global vk* (a5, codex)
[x] T123 FRAMEGEN=5 fg_flow in layer + FLOW_LOG: move 19/19 frames ~(16,0), gray 0 motion (codex)
[x] T124 P3 GameProfileForm + GameProfilesActivity editor, 7 JVM (codex)
[x] T125 probe: XR24 upload data_sum>0 glerr0 + full-screen tex draw alpha1, readback still 0 (done by reviewer; accept >=6 commits was my bug) (codex)
[x] T126 ThermalFpsGovernor 7 JVM + AndroidThermalSource + LODOS_FPS_AUTO env (codex)
[x] T127 ring adaptive spin: burst p50 0.26->0.28us, sparse cpu 821->111ms (sparse p50 6.9->73us tradeoff) (codex)
[x] T128 SCENE_PROBE: upload data_sum>0, rect raster ok, textured draw reads 0,0,0,255 (codex)
[x] T129 FpsAutoController -> run/fps_target + LODOS_FG_FPS_FILE, JVM ok (codex)
[x] T130 lodos-fg fps cap: a2 absolute cadence, cap30 2.03s fps=30.00, file20 3.04s (codex)
[x] T131 Turnip KGSL arm64 bionic build/turnip/libvulkan_freedreno.so (mesa 26.2.5 + patch export vk_icd*) (codex)
[x] T132 DeviceClass + LODOS_UI/LODOS_GPU_DRIVER env, 6 JVM (codex)
[x] T133 GameProfile fpsCap -> LODOS_FG_FPS_CAP, 4 JVM (codex)
[x] T134 GDPA misses stay 56: negative verdict, residuals legit (D27), closed by reviewer
[x] T135 Turnip staged in APK + TurnipIcd json + VK_ICD_FILENAMES, 3 JVM (codex)
[x] T136 glesprobe native zink on Arc: rgba/bgra/rowlength/subimage/rgbx all red; mipdefault black (expected) (codex)
[x] T137 P4 TABLET Turnip: Adreno 740 api 1.4.354, device+1MiB map ok, no system loader (codex)
[x] T138 P4 CompositorIni metrics->mode/scale, ProbeActivity wired, 6 JVM (codex)
[x] T139 guest glesprobe via bridge: all textured cases 0,0,0,0, rgbx_shader 0,0,0,255 -> draw ok, texture data lost in bridge (BATCH=NOBATCH) (codex)
[x] T140 16KB align: 14 libs bad=0 (termux JNI rebuilt from pinned src) (codex)
[x] T141 TABLET Turnip compute sum=1048576 7.2ms (codex)
[x] T142 doc+regress: Arc BATCH+NOBATCH rgba/bgra/rgbx/solid red, T118 regress ok (a13 haiku); AHB host-alloc zero-copy hint kept in task
[x] T143 Turnip glibc aarch64 KGSL build/turnip-glibc + icd json (codex)
[x] T144 TABLET guest proot glibc Turnip compute sum=1048576 11.7ms (codex)
[x] T145 GuestGpuEnv glibc Turnip ICD + kgsl bind, 5 JVM (codex)
[x] T110 launcher->DisplayActivity phoc/phosh app uid, phosh --unlocked, swipe diff 54 on 1220x2712 (a13, codex)
[x] T146 VKB_TRACE server trace on Arc: 8 CmdCopyBufferToImage, no host_image_copy, 0 UpdateDescriptorSets (no SRCSUM) (codex)
[x] T147 KEYBOARD(a) squeekboard auto-OSK on PC phosh: GDK_BACKEND=wayland unit, TR layout via globe key, diff_bottom 0.85 (a6 haiku)
[x] T148 KEYBOARD(b) IME app side: pure LodosInputEditor, 18 JVM (a3 haiku); UTF-16 vs codepoint delete -> T152
[x] T151 TABLET guest GLES zink on glibc Turnip: RENDERER zink Turnip Adreno 740, all textured cases red (a1 haiku)
[x] T150 ROOT CAUSE R55: ICD UpdateDescriptorSetWithTemplate param order (set,template) -> textured cases red via bridge BATCH+NOBATCH (a2 haiku; accept regex was reviewer bug, closed by reviewer)
[x] T149 P5 CI base: scripts/ci-native.sh host cargo tests + .github/workflows/ci.yml (pure PC lane)
[x] T152 KEYBOARD(b2) app ImeSession + ime.sock LocalServerSocket + show/hide + UTF-16 delete fix (gradle lane)
[x] T153 KEYBOARD(b3) guest native/lodos-ime crate: codec + vectors + socket client + input-method-v2 (feature wl) (pure PC lane)
[x] T097 phoc zink renderer on Arc via bridge, PNG nonblack (a25, after R55 fix); output y-flipped -> T164
[x] T154 KEYBOARD(b4) lodos-ime Key -> zwp_virtual_keyboard + memfd keymap, 15 tests (live delivery untested)
[x] T155 KEYBOARD(b5) KeyboardMode setting -> LODOS_OSK=squeekboard|none LODOS_IME=0|1, km=6 proto=9 session=8
[x] T156 KEYBOARD(b6) guest keyboard-env.sh LODOS_OSK/LODOS_IME/XKB + lodos-ime.service
[x] T157 static musl lodos-ime x86_64+aarch64 (scripts/build-lodos-ime.sh), 15 tests (a1 haiku)
[x] T158 KeyboardLayout 8 layouts -> XKB_DEFAULT_LAYOUT, settings spinner, 8 JVM (a1 haiku)
[x] T159 KEYBOARD(b8) liblodos_ime.so static aarch64 in APK + guest bind, 4 JVM
[x] T160 KEYBOARD(b9) lodos-ime dry-run + sock E2E ğşıİ, 17 tests (blocked only by my accept bc bug)
[x] T161 TABLET glesprobe bench zink/Turnip 1077fps 7940Mpix/s
[x] T162 TABLET glmark2 zink/Turnip score 201 (null-glesv2 offscreen 1280x720, a1)
[x] T163 PC glmark2 native 4754 / zink 3691 on Arc (x11-gl flavor)
[x] T164 wlroots NODRM readback y-flip fixed (corr upright 1.000)
[x] T172 RESEARCH zero-copy: bridge compositor code lives in labwc-android (unread); tawc gl_import.rs = AHB import ref; tawcroot = proot alt
[x] T170 TABLET glmark2 diag: frame-end=finish 271 vs 230 base; no env helps, no default change
[x] T171 PHONE Mali PanVK-kbase glibc in guest: vulkaninfo PanVK-G720 MC7, zink glesprobe 790-1230fps, accept PASS (a2)
[x] T173 ahb_import.rs (tawc port, feature ahb-import) 6 host tests + ndk -P29 build; unreachable from exports -> runtime T178
[x] T174 labwc-android zero-copy doc (GPL-2.0-only -> clean-room default; 4 follow-ups)
[x] T176 tawcroot spike: true200 ~260ms vs proot ~480ms, getcwd gap -> T179; verdict spike-on-phone, keep proot
[x] T177 PanVK-kbase glibc cross build: accept PASS on existing tree (a7 haiku; kbase strings, ICD, README license)
[x] T178 TABLET ahb-selftest bin: AHB_IMPORT_OK px=255,0,0,255 (shell uid)
[x] T179 tawcroot chdir patch patches/tawc + README + UPSTREAM row; pwd=/ , true200 313 vs proot 445ms
[x] T180 docs/research/mali-ahb-import.md: CLC = -Dmesa-clc=system (solved); zero-copy only via kbase MEM_IMPORT of AHB dmabuf (unverified)
[x] T181 zenithblue PanVK-kbase glibc build 986/986, LOCAL-ONLY; csf-v11 series skipped (G720 arch12 maybe uncovered)
[x] T182 kbase-license.md: JimVulkan/mali-panvk@58f2c55 MIT G720/CSF = shippable candidate; icecream95 lead not found
[x] T183 GuestGpuEnv panvk branch (<filesDir>/gpu/panvk, bridge fallback), 11+6 JVM
[x] T184 build/panvk-jim-glibc libvulkan_panfrost.so aarch64 glibc, /dev/mali0+kbase strings, no patches; not device-tested
[x] T185 Settings Import GPU driver (SAF, ELF validator, atomic copy) 11+11 JVM; rotation loses picked lib -> T187
[x] T186 TABLET phoc gles2 zink/Turnip Adreno740 nested, PNG stddev 12.5 (needs WLR_RENDERER_ALLOW_SOFTWARE: surfaceless swrast winsys on KGSL); PNG y-flipped (old wlroots build) -> T191
[x] T187 driver import pendingLib survives rotation (onSaveInstanceState), 3+11 JVM (a1)
[x] T188 kbase_kmod.c: own ioctl defs, no GPL headers, MIT; header XclipseTools vs LICENSE JimVulkan -> VERDICT ask-author (a1)
[x] T189 scripts/phone-guest-panvk.sh DRY_RUN ok (jim build preferred, mali0 bind, vulkaninfo+glesprobe); device-unverified
[x] T190 opt-in -Plodos.panvkDir asset + BundledDriverInstaller (9 JVM, opt-in APK verified); copies 22MB asset each start -> T193
[x] T191 tablet wlroots always rebuilt (sha-idempotent), PHOC_RENDERER=zink|pixman, corr upright 1.000 (a1)
[x] T192 TABLET phosh on zink/Turnip: PASS a3 (renderer Turnip Adreno740, std 7.5 bright 4669, phosh ready 4s), docs/screens/T192-tablet-phosh-gpu.png
[x] T193 installer manifest fast path (lib size+sha256), 13 JVM
[x] T194 S4 prebuilt: primary Hangover 11.16 debian13 arm64 tar (ARM64EC+FEX), fallback Kron4ek wine 11.22 wow64 + box64; tar unverified -> T195
[x] T195 scripts/fetch-hangover.sh sha256 = API digest, 4 debs + dxvk-v2.7.1 tar, wine=/usr/bin/wine (a1)
[x] T197 Preset.runtime, hangover drops BOX64_*, HODLL64=libarm64ecfex.dll, 13 JVM (a1)
[x] T198 GameLaunch .exe -> launcherFor(runtime) (hangover /usr/bin/wine | box64 wine64), 11+13 JVM
[x] T199 DXVK 2.7.1 classified + scripts/guest-hangover-dxvk.sh DRY_RUN (x64/x32; arm64ec skipped -> T200)
[x] T200 tools/pe-chpe.py: dxvk arm64ec/ dlls = CHPE arm64ec; DXVK_ARCH default arm64ec
[x] T201 WinePrefixPlan wineboot+DXVK prelude, 8+14+13 JVM (code landed in T200 commit, race)
[x] T202 PHONE phosh on zink/PanVK-G720 MC7 (a4 haiku): GNOME_ABOUT_GPU=zink PanVK, PNG std 8.7, ready 8s (docs/screens/T202-phone-phosh-gpu.png) = GPU DESKTOP ON PHONE
[x] T203 vkd3d-proton 3.1 fetched (x64/x86 PE, no CHPE) + VKD3D=1 installer DRY_RUN (a2 opencode)
[x] T204 bug report (accept PASS) BUT duplicated T040 org.lodos.app.bugreport -> T207 dedupe
[x] T205 PanVK tarball packager (accept PASS: manifest sha, deterministic)
[x] T207 bug report deduped into bugreport/ (27 JVM); blocked was reviewer accept regex false positive (fixed, rerun PASS)
[x] T208 scripts/make-driver-index.py drivers-index.json schema1 (junk skip, deterministic, rc2 empty) (a1 haiku)
[x] T209 app DriverIndex parse+pick, 15 JVM tests (opencode; also fixed HEAD compile: buildConfig + DisplayActivity IME field)
[x] T242 ahb_pool fd-leak test per-fd EPIPE probes (5x cargo test green) + input_map digit/ALT/SHIFT fixes, 2 ignored tests enabled (opencode)
[x] T215 vk-bridge desc-template PLT reloc 0x00 on coord PC (runner)
[x] T243 app AHB-WSI sock bind + LODOS_AHB_WSI_SOCK/LODOS_ZERO_COPY env, JVM tests (gradle)
[x] T244 ahb_listen.rs accept4 loop + run_listener_at + SEQPACKET session test, 80+3 tests (zai a1; review84 checked)
[x] T245 icd ahb_wsi_select.c path select 4 tests; coord fixed test mock (recv on listen fd, no accept) review84
[x] T249 ahb-e2e-test.sh --lodos-wl real headless binary + C client PASS (a3 opencode; review86 diff ok)
[x] T210 scripts/check-patch-docs.py + README/UPSTREAM fixes (pure PC)
[x] T252 icd HELLO 500ms poll timeout (env override) + select falls back shm rc0, 5 tests (opencode deepseek a1, review85 ok)
[x] T253 icd wsi_ahb_swap.c create/destroy slot-set, shm fallback, 3 mock tests (opencode deepseek a1, review85 ok)
[x] T254 PHONE Files usable (a5 build fixed, release APK ready, user install approval needed)
[x] T255 wsi_ahb_swap create/destroy hooked in ICD swapchain (wsi_wayland.c), ahb_wsi_unity.c, exports unchanged (zai a1)
[x] T256 wsi_ahb_swap_write rows->slot mmap +2 tests, 8 tests PASS (orfree a1; review87 ok)
[x] T257 ahb_listen slot_checksum FNV-1a (pread) + AHB_WSI_SUM log + test, 57 tests (orfree a1; review87 ok; commit also swept coord GuestLaunch fakeproc, R67)
[x] T258 e2e pixel match guest GUEST_SUM == host AHB_WSI_SUM on lodos-wl (zai a4; impl loosened mock grep in accept, equivalent, review ok)
[x] T259 wsi_present_one mirrors frame into AHB slot, shm kept; review89: release fence closed w/o wait -> T263 (opencode deepseek a3)
[x] T260 docs/design/wlr-ahb-target.md: bridge=stubs, labwc-android GPL-2.0 ref-only, tinywl-ANativeWindow GPL-3.0 allocator pattern; patch 0003 plan ~610 lines, 5 steps
[x] T261 GPU e2e vkcube via ICD mirrors into AHB slots on Arc: sums=60 distinct=60 (+LODOS_AHB_WSI_SUM_EVERY)
[x] T262 wsi_ahb_swap slots mapped once at create + padded stride test, 9 tests (opencode a1)
[x] T263 ICD AHB mirror waits release fence (wsi_ahb_wait_fence 100ms, 3 pipe tests)
[x] T264 Settings zero-copy spinner (default off) -> DesktopLaunchPlan zeroCopy, 23 JVM tests
[x] T265 T260-1 wlr_allocator over AHB slots (native/wlr-ahb), 5 mock tests; release fence waited
[x] T266 parity bench pc: cpu1 1.01 cpuN 0.98 fs 0.17 spawn 0.50 (proot syscall cost), docs/parity/pc-20261201.tsv
[x] T267 PHONE parity run + docs/PARITY.md (laptop parity table, GPU cite, hard limits; deps T266)
[x] T268 T260-2 gles2 red into AHB slot on Arc (ZERO_COPY_RENDER_OK); a2 hand-relinked libwlroots RUNPATH rt-libs -> T272
[x] T269 wsi_ahb_swap_destroy drains queued RELEASE before FREE (test fails w/o drain)
[x] T277 research wine W^X/SELinux: docs/research/wine-android-wx.md VERDICT patch hangover wine map_image_into_view anon-copy fallback (conflicts D33 reuse-debs -> decide after T279)
[x] T276 systemd spike: real --user dies on cgroup2; VERDICT shim (docker-systemctl-replacement + small systemd1 D-Bus subset) -> T285 (opencode)
[x] T278 scripts/spike-sandbox.sh bwrap ns for guest spikes (R78 fix)
[x] T280 tablet app showcase: GPU desktop via real app path, Turnip zink PNG (opencode)
[x] T281 tablet landscape mode fix, JVM test (haiku)
[x] T283 staged install progress UX (gradle)
[x] T285 systemd shim ship+sandbox selftest (pure PC, T276 verdict)
[x] T290 wine anon-copy patch+README+UPSTREAM (a2) accept PASS
[x] T292 DisplayActivity orientation lock (phone portrait/tablet locked) JVM test, accept PASS
[x] T290 wine anon-copy patch  [x] T291 native health  [x] T292 orientation lock  [x] T293 live-rotation research (defer)  [x] T294 lint baseline
[x] T295 systemctl shim wired (guest-setup/pc-guest)  [x] T296 systemd1 shim research VERDICT reuse glaulher/systemd-user-shim  [x] T297 app shim install+test
[x] T302-T309 shim chain done (T308 patch0004 StartUnit target w/o unit->FileNotFound)  [ ] T306 PHONE shim smoke (phone off adb)  [ ] T310 scope tracking patch0005 (PC)  [ ] T311 unit loading Wants= patch0006 (PC, carbon, deps T310)  [ ] T312 app shim bus env wiring test (gradle)
[x] T306 T310 T311 T312 shim phone smoke/scopes/target Wants/app env  [ ] T317 shim JobRemoved+oneshot 0007 (PC)  [ ] T318 PHONE shim in real app session  [ ] T319 shim upstream PR draft (docs, deps T317)
[x] T314 T315 T317 T318 game-mode research/launcher UI/shim jobs/phone app shim  [~] T316 T319 T322  [ ] T313 T320 T321  [ ] T323 lodos-wl game globals+kiosk (codex)  [ ] T324 GameLaunchRequest+GameSessionPlan (gradle,codex)  [ ] T325 lodos-game-run wrapper+units (PC,agy)
[x] T319 T322 T324 T325 done (review: ok)  [ ] T323 game globals now deps T313 (user: game mode later)
[x] T326 proot 0001 ioctl arg filter  [ ] T327 PHONE ioctl bench (deps T326)  [x] T328 tawcroot build script (accept path bug was reviewer's)  [x] T321 PC app matrix: GSK cairo -50% cold, 4 core apps missing
[x] T329 T330 T331 T332 (PC env, app env, 7/7 PC apps OK, tawcroot PC viable opt-in)  [ ] T333 PC nautilus 7.2s root cause (pcdisplay, agy)  [ ] T334 app Tracker3/LocalSearch3 mask + JVM test (gradle, codex)  [ ] T335 proot 0002 PROOT_FAST_FSTAT opt-in + bench (PC, codex)
[x] T333 T334 T335 (nautilus 7.0s pre-wayland stall NOT isolated; app tracker mask; proot 0002 fstat 13->0.13us)  [ ] T336 nautilus strace gap proot/bwrap A/B (pcdisplay, agy)  [ ] T337 fast-fstat safety/gain check script (PC, agy)  [ ] T338 app opt-in fast-fstat session-only + JVM test (gradle, codex, deps T337)
[x] T320 T327 T337 T338 (phone startup: cairo -0.6-0.8s, nautilus ~9s; ioctl 130->0.36us; fast-fstat unsafe+no gain; opt-in)  [~] T336  [ ] T340 PHONE GPU crash ladder+bt (agy)  [ ] T341 app no-portals env (gradle, codex)  [ ] T342 RESEARCH reuse GPU present w/o render node (PC, agy)  [ ] T339 T316 deps T340,T342
[x] T360 tawcroot phosh ok (tawc 0002 SCM_CREDENTIALS), PC apps tawc 5-20% faster  [x] T361 VERDICT fix-needed NEED_MMAP free  [x] T362  [x] T363 PanVK kbase 0002 NEED_MMAP MEM_FREE (built; phone verify via T316)  [x] T364 tawcroot 11/11 apps OK but fake-root -> Nautilus +7s, VERDICT proot-stays  [ ] T365 phone tawcroot A/B (phone, deps T364,T366)
[x] T339 (phone GPU sw-WSI 31 vs SW 10 FPS, phoc pixman) T343 (PanVK -Dplatforms=wayland) T344 (uid1000 nautilus 7s->0.18s) T346 (fc-cache stamp)  [~] T347  [ ] T345 T348 T316(deps +T351) T313  [ ] T349 PHONE APK session GPU e2e (deps T345,T347)  [ ] T350 PC basic apps firefox/libreoffice/papers/file-roller (pcdisplay, agy)  [ ] T351 RESEARCH T316 zero-copy plan onn-native-gpu (PC, agy)
[x] T345 GPU ladder a-e ok (zink/PanVK G720) [x] T351 zero-copy plan=adapt onn-native-gpu [x] T352 038 crc munmap [x] T355 [x] T356 | [~] T316 a4 DMABUF=0 (client binds wl_shm only) [ ] T358 DIAG Mesa WSI shm choice+patch (codex PC) [ ] T359 120Hz code half (codex gradle) [ ] T353 phone measure (deps T359) [ ] T348 T357 phone [ ] T354 research
[x] T348 (tawcroot phone: phosh dies on Wayland conn -> T360 PC) T354 (DroidDeck/Steam ARM64 research) T358 (kbase_dmabuf gated on DRI3 opt-in -> patch 0001) T359 (120Hz code)  [~] T360  [ ] T316 a6 (phone, max9) T353 T357 (phone)  [ ] T361 kbase BO export FD audit (PC, agy)  [ ] T362 phone-gpu-client reconnect retry (free)
[x] T370 app tawcroot opt-in  [x] T372 README EN  [-] T368 parked (D42)  [-] T369 blocked 3x (codex benched, never coded) -> [ ] T373 proot 0003 patch+equiv (PC, codex)  [ ] T374 bench+VERDICT (PC, agy, deps T373)  [ ] T375 RESEARCH CSF 0xc1 (PC, agy)  [~] T316 a8/9
[x] T373 proot 0003 (equiv 451) [x] T374 no-gain [x] T375 0xc1=L1 translation fault | [ ] T316 todo deps T379 (max11) [ ] T377 RESEARCH upstream kbase fork diff (PC agy) [ ] T378 PanVK 0004 faultlog (PC codex) [ ] T379 PHONE fault VA->BO (deps T377,T378) [~] T357 [ ] T376 CI
[x] T377 kbase fork diff (VERDICT port-1 yo-www 014)  [x] T378 0004 faultlog  [x] T357 app GPU GskGL (used legacy driver dir)  [!] T371 reopened (hollow PASS: wallpaper PNG)  [ ] T379 fault capture (phone)  [ ] T380 port yo-www 014 as 0005 (PC, codex)  [ ] T376 CI (PC, codex)  [~] T353 120Hz
[x] T380 0005 fd-props (SEEK_CUR; 014 already in pinned series) [x] T371 MangoHud a4 real (fps/frametime/gpu_name/cpu/ram; gpu/temps n/a) [x] T353 120Hz code ok, HyperOS caps 60Hz, app scroll 15 FPS [x] T381 anicraft purged | [ ] T382 PHONE app scroll >=30 (codex) [ ] T379 PHONE fault capture [ ] T316 deps T379 [ ] T383 APP GPU_DRIVER log+reset+default panvkDir (gradle codex) [ ] T384 RESEARCH smooth shm present reuse (PC agy) [~] T376 CI
[x] T376 CI fixed [x] T379 0xc1 = 0002 stored mmap cookie (VA 0x41000) [x] T383 GPU_DRIVER log+reset | T316 a10 removed 0002 -> no fault but glmark2 hangs after 1 frame -> [ ] T385 PHONE hang+import VA diag (agy) [ ] T386 stall auto-capture in gpu-client script (PC agy) [ ] T384 (reset, infra) [ ] T382 (reset, deps +T384) [ ] T316 deps T385 max13
[x] T316 a12 (0006 sw-sync-less fd; GPU 18 vs SW 14) T323 T384 T386  [x] T385 superseded by T316  [ ] T313 reopened (own phoc session)  [ ] T388 lodos-wl damage-only copy (PC)  [~] T365  [ ] T382 T387
[x] T388 damage-row copy 44us vs 4562 full [x] T365 phone tawcroot 35-55% faster | [!] T389 blocked 5x -> split: [ ] T390 PHONE app glmark2 SIGSEGV+bundled driver (agy) [ ] T391 PHONE app phoc 0003 AHB dmabuf>0 shm=0 (codex, deps T390) [ ] T387 FPS limiter (deps T316 only, max6) [ ] T392 PC gles2 dmabuf pacing A/B (pcdisplay agy) [ ] T393 APP fast-runner tawcroot setting (gradle codex) [ ] T389 integration (deps T391,T387)
[x] T393 tawcroot setting (code in T392 a1 commit, R67) [P] T392 parked (zero-copy parked 12-03) | [!] T394 blocked 5x (cairo 7 FPS, ngl 1-2 FPS PanVK tiler OOM) -> [ ] T396 PHONE scroll stage profile+A/B (codex) [ ] T394 reset deps T396 [ ] T395 deps cleared (keeper fix) [ ] T397 RESEARCH PanVK tiler heap OOM (PC agy)
[x] T395 black=keeper overlay fixed [x] T396 BOTTLENECK pacing (client 41ms, copy 11ms) [x] T397 tiler OOM=missing csf-v11/043 [x] T398 0007 tiler heap renewal [x] T399 zc 2-in-flight | [!] T394 22-26 FPS -> [ ] T401 lodos-wl async SHM copy + frame-done at vsync (PC codex) [ ] T394 deps T401 [ ] T390 deps T394 dropped (phone) [ ] T402 SPIKE PC GNOME 49+ proot+shim (codex) [~] T400
[x] T399 T400 (0003 EGL fence fd presents, PC llvmpipe; phone unmeasured) | [!] T401 reopened (hollow: tests std threads, copy still sync in commit) max6 [!] T402 reopened (dpkg chown EINVAL, no GNOME run) max5 | [ ] T403 Flatpak spawner PoC vendor DroidDeck (PC, agy) | phone: T394 (deps T401) T390 wait phone
[x] T402 GNOME 51 sid headless STARTS (elogind; _loginUser null, shim unexercised, PNG diagnostic only) [x] T403 Flatpak spawner PoC (no real flatpak run) | [!] T401 hollow 3rd time (test-local ShmCopyWorker, commit still sync) -> todo max8 w/ code recipe + stricter accept | [ ] T404 PC gnome-session+systemd1 log+real screenshot (codex) [ ] T405 RESEARCH GNOME51 display into our host (agy) [ ] T406 real flatpak run via spawner (agy) | phone: T394 (deps T401) T390 wait phone
[x] T401 a7 real async (lib.rs:1354) [x] T405 GNOME51 display=headless ScreenCast+PipeWire [x] T406 flatpak real run 343ms (ro-bind writable) [x] T390 bundled PanVK 294 FPS [x] T407 GameNative fetch (box64 bionic-only) [x] T408 games/play flavors (coord fixed accept) [x] T411 gamepad overlay | [!] T391 HOLD (game first) [!] T404 no real screenshot, parked until game demo done (use T405 ScreenCast path) [U] T394 HOLD | [ ] T412 glibc Box64 deb (PC codex) [ ] T409 PHONE wine (deps T412) [ ] T410 PHONE Hades (deps T409)
[x] T412 glibc box64 | [!] T404 blocked 4x (0-byte shot) -> todo a0 max3 agy, hint --headless --virtual-monitor | [P] T391 status user (game hold) | [ ] T414 RESEARCH game launcher (agy PC) [ ] T415 gamemode setup script (codex PC, deps T414) | T413 deps +T414,T415
[x] T414 T415 T416 (launcher research, gamemode script, one app targetSdk 28) | [!] T391 blocked 4x (AHB-only OK; glmark2 zink no swapchain -> no commits; shm client -> SHM) -> rewritten: simple-shm windowed, >=300 AHB, direct-scanout hint | [ ] T419 PHONE app glmark2 real swapchain (codex, deps T391) | T389 deps +T419 | AŞAMA1 only, no other queue (user)
[x] T420 PC game-mode Xwayland(:77, host owns :1) on headless lodos-wl PNG ok; input unverified | [x] T421 VERDICT blocker NEEDS_DRI3 | [ ] T422 RESEARCH GN X server DRI3/Present reuse (PC agy) -> T410 deps +T422
[x] T422 PICK=C (wrapper readback; GN X server = Java DRI3 AHB modifier 1255, not reusable standalone) | [ ] T423 PC sw-WSI vkcube on no-DRI3/no-MIT-SHM X :77 real GPU (pcdisplay agy) [ ] T424 RESEARCH GN wrapper honors MESA_VK_WSI_DEBUG=sw + Mali linear hostvis (PC agy) | T410 deps +T423,T424 + REVIEW path C | T409 phone todo
[x] T423 sw-WSI on :77 no DRI3/MIT-SHM, Arc 1716 FPS, RENDERS_ON_GPU=yes  [x] T424 GN wrapper honors sw, Mali linear hostvis  | [ ] T425 phone-wine path C wiring + scripts/hades.sh (PC edit, agy) [ ] T426 RESEARCH HUD for bionic wine (PC agy) | T410 deps +T425,T426 | T409 waits phone
[x] T425 path C wiring (phone-wine.sh --exe, hades.sh; coord moved Hades path to orch/local/env HADES_EXE) [x] T426 HUD = Android-side view (GN PerformanceHudView ref), no MangoHud | [ ] T427 APP HUD overlay (gradle codex) [ ] T428 display-host presented-frame JNI counter (PC codex) | T410 deps +T427,T428 | T409 waits phone (offline)
[x] T427 HUD overlay (FPS stub -1) [x] T428 presentedFrames JNI counter | [ ] T429 wire HUD FPS->presentedFrames + hades.sh --ez hud (gradle codex) | T410 deps +T429 | phone offline: T409 waits
[x] T429 HUD FPS->presentedFrames + hades.sh LODOS_HUD=1 | [ ] T430 PC phone-wine.sh --stage-only dry run (kernel32/NEEDED libs, codex) | T409 deps +T430 max8 | phone offline; AŞAMA1 freeze -> only 1 PC task queued (no out-of-stage filler)
[x] T430 stage-only PASS (kernel32 from Proton x86_64-windows, MISSING_LIBS=0) | T409 runnable (phone offline) | no PC filler: staged box64 bionic, no qemu -> PC runtime smoke impossible
[x] T431 install-once overlay [x] T432 jniLibs freshness [x] T433 startup ok (stale JNI was cause; 2.1s first present) [x] T434 GN wine src: no Android exec path | [!] T409 9x ntdll exec-prot -> cause = run-as domain (runas_app denies execmod, T279) -> [ ] T435 PHONE debug app-process exec wxtest/wine untrusted_app vs runas (codex) | T409 todo deps +T435 max12
[x] T441 GN launch chain doc | [!] T439 a12 hollow KT_ERRORS=0 (javasteam SNAPSHOT unresolvable; closure exempted SteamApp.kt which imports dragonbra) -> coord removed javasteam dep, todo max14 + REVIEW cut SteamApp | [ ] T442 RESEARCH+FETCH GN imagefs archive (PC agy) | T440 deps T439 (+imagefs per T442)
[x] T442 imagefs_bionic.txz fetched (no wine inside) | [!] T439 a14 closure 1277 errs -> abandoned closure; todo max16 DEPTH-0 recipe (stub only 31 imports com.winlator uses); coord disabled :app->:winlator dep (was breaking :app) | [!] T438 a5 failed on that build break -> todo max7 + diag REVIEW | [ ] T443 RESEARCH+FETCH GN default Proton wcp (PC agy, feeds T440)
[x] T444-T448,T450-T454,T459-T460,T466-T468,T471,T473 | [ ] T469 phone Steam load (haiku) -> T470 security (deps T469) -> T472 stability (deps T470,T475) | [ ] T474 screencap heads-up guard (deps T469) | [x] T475 HttpRootfsRepo atomic+.part (gradle, needs_phone=no) | [ ] T476 O-7 steam/gog asset licenses (PC, needs_phone=no) | [ ] T477 selftest+ime warnings (PC, needs_phone=no) | [U] T464 (deps T460,T469) -> T449,T455-T458,T461-T463,T465 | [!] T389 parked (scroll 47 OK)
[x] T571 lodos-wl: replace T538 allow(dead_code) x16 with cfg(test)/removal (free, local)
[x] T621 release prep (haiku a1: VERSION 0.1.0-pre-alpha, CHANGELOG, notes, site/README download) | [ ] T629 fix download 404: release.yml +LodOS.apk asset, site FAQ/roadmap (free, local, prio 12) | T489 REVIEW flaky lodos-init test, accept shows output
[x] T622 rootfs archive, T628 CI, T603 Steam logout/FH4, T630 Flathub, T489, T491, T613 (12-11 accept PASS) | [ ] T620 a1 fail (pre-existing quoter tests) -> deps T487 (quoter test fix, running a2)
[x] T614-T617,T624,T625,T487,T490,T492,T620 (12-11 accept PASS) | [ ] T633-T638 queued (PC local free, prio 70): +2 unit tests wine-launcher/ime text+proto/init graph+log/rootfs | T623 prio 30
[x] T633-T638,T623,T632,T610,T469 (12-11 accept PASS) | [ ] T639 RESEARCH Steam QR CM 60s drop (agy, prio 18) T640 locales rebrand T641 THIRD_PARTY licenses (free local, prio 30/32) T642-T643 +2 tests audio-relay/wine-launcher (free local 70) T644 RESEARCH video R/B swap (agy 50) | T504 impl haiku->codex
[x] T639-T644,T478,T597,T618,T627 (12-11 accept PASS) | [ ] T645 Steam QR keep authSession (codex emu, prio 16, user bug) T646 R/B per-AHB format + rebuild renderer .so (codex, 26) T647 phone verify (agy, 27, deps T646) | T648-T651 PC local free (shellcheck, rootfs tests, MangoHudConfigTest, check-site.sh)
