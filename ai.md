# ai.md — LodOS state (AI-oriented, terse; read FIRST, update after every step)

## META
created:2026-11-26 | lang(user):tr | status:RUNNING via systemd --user lodos.service (orch/run.sh)
roles: claude=coordinator/reviewer ONLY | agy=implementer
agy:~/.gemini/bin/agy -p "<task>" --model M --output-format json --dangerously-skip-permissions --add-dir /mnt/SSD/LodOS
models: default=gemini-4-neon-high | hard=gemini-4-carbon-high | trivial=gemini-4-neon-low
rules: minimize claude tokens; never re-read chat history; this file = source of truth; daily checklist -> ~/Masaüstü/LodOS-YYYY-MM-DD.md
orch: orch/run.sh PARALLEL lanes (LANES=3; exclusive resources phone/gradle/pcdisplay via orch/state/running/<id>; commits under flock)(next todo task->agy->accept script->git commit; last attempt=carbon; max fail->blocked) | review.sh=claude -p checkpoint every 2 done/blocked or when queue empty (cooldown 1h on claude limit) | checklist.sh->desktop | tasks: orch/tasks/T###.md (FORMAT.md) accept: orch/accept/
shutdown policy: implementer order agy -> codex (sandbox workspace-write) -> grok (sandbox profile lodos in ~/.grok/sandbox.toml) -> (no claude implementer: all out -> wait <=90min else poweroff), 5h cooldown on quota; claude = coordinator/reviewer only; touch orch/AGY_OFF / CODEX_OFF / GROK_OFF to disable one | agy quota -> next implementer (3h agy cooldown), then agy resumes; alternates forever | claude limit while agy out -> shutdown (waits if agy back <=90min) | no runnable work -> notify 5min w/ cancel -> systemctl poweroff | touch orch/NO_SHUTDOWN disables | phone battery <=15% (<=5% if charging) -> notify 2min w/ cancel, save, poweroff
phone keeper: lodos-phone.service (orch/phone/watch.sh) runs keeper.sh on phone: brightness 0 after 1min no input while work active; restores on input/unplug/screen-off; phone batt<=15% -> lock phone, stop runner, commit, poweroff PC
sudo: none given; agents write NEEDS_ROOT in NOTES -> status user -> user runs cmd

## GOAL
single APK, rootless, NO termux, NO termux-x11. Full Linux on Android: GPU accel, wayland, GNOME-family UI (touch like ubuntu-touch), apt, x86_64 linux apps (box64/fex), wine, game mode. Order: phone -> tablet -> generalize -> github (GPL-3).

## ENV
pc: arch-based linux, 133G free on /mnt/SSD | sdk:~/development/android (platforms 33-36, build-tools 30/34/35, ndk 23.1 ONLY -> need newer ndk r27+) | jdk17
phone(P1): POCO X7 Pro "rodin" 2412DPC0AG, adb serial in orch/local/env (not committed), Dimensity8400 (8x A725, no LITTLE), Mali-G720, 12G, HyperOS, 4K pages, no root
tablet(P2): Tab S9 Ultra, SD8G2/Adreno740, no root

## DECISIONS (D#)
D13 S1 bridge per T003: IPC (no in-process libhybris); host=bionic-vulkan-wrapper (BCn compute, Mali fixes) + own vk.xml-generated C bridge w/ per-thread shm rings + SCM_RIGHTS
D1 base distro=Debian 13 (elogind avail, GNOME48 still non-systemd builtin mode, Mobian proves phosh). fedora/arch later as alt rootfs.
D2 UI: phone=Phosh(phoc/wlroots nested) | tablet=GNOME (risk R4) | fallback=Plasma Mobile
D3 no systemd: mini-init + dbus + elogind + systemctl-shim
D4 exec: proot shipped as lib*.so in APK, guest exec via proot loader mmap -> modern targetSdk OK (UserLAnd precedent)
D5 display: own Android-side minimal Wayland host (libwayland-server, xdg-shell, linux-dmabuf, input) -> SurfaceView via AHardwareBuffer; compositor (phoc/mutter) nested inside
D6 GPU mali: Vortek-like bridge (guest glibc vulkan ICD -> IPC -> host bionic Mali vulkan); GL via zink. Same process as wayland host => zero-copy present. adreno: turnip kgsl build.
D7 compat: box64 primary, FEX experimental; wine ARM64EC + fex/box64 wow64
D8 game mode: per-game fps cap, thermal-headroom auto fps (Android thermal API), PerformanceHint, FSR scale, mangohud, touch controls, profiles (Hades first)
D9 dist: github releases + f-droid + obtainium; google dev-verification handled at release time
D11 langs: Kotlin=android app/UI/lifecycle | Rust=new native daemons (wayland host via smithay, audio bridge, mini-init/logind shim, launcher, IPC) via cargo-ndk | C=vulkan ICD/bridge + patches to existing C projects (proot, mesa, box64)
D12 until apk install works: spike native bits via adb push /data/local/tmp (shell uid) — proot/vkprobe/rootfs
D14 runner runs accept scripts with LC_ALL=C (tr_TR breaks [A-Za-z]/case ops)
D15 app sockets: path AF_UNIX under <filesDir>/run (T017); adb spikes keep abstract + native/unix2abstract shim
D16 keep >=2 needs_phone:no tasks queued so runner doesn't idle/poweroff when phone drops
D17 desktop bring-up on PC first (x86_64 guest + lodos-wl headless, pixman) then port to phone; PNG screenshots in docs/screens/
D18 WSI lives guest-side in ICD (surface/swapchain local objects, present=readback->wl_shm now, AHB later); host never sees WSI
D19 audio v0 = guest pulseaudio raw-PCM unix sink -> Rust lodos-audio -> AAudio (T049); pipewire later
D20 lodos-fg started early (T068, offscreen FSR1 core) as pure-PC lane filler; present hook after
D21 runner pcdisplay detection greps task text -> non-display tasks must avoid words lodos-wl/phoc/phosh/wayland(lowercase)/pc-guest
D22 implementer sandboxes may lack GPU: never add SwiftShader/llvmpipe fallbacks to GPU harnesses; GPU proof only from runner accept (real GPU); accepts reject sw renderers
D23 S1 GPU path stays vk-bridge; Venus/vtest not adopted (T055: virgl Android build blocked on epoxy, no perf data); revisit only if bridge hits a wall
D24 lodos-fg output size: currentExtent if defined else LODOS_FG_OUTPUT=WxH (app passes display size); layer reports currentExtent=scaled(output); undefined+no env -> passthrough
D26 lodos-fg FRAMEGEN modes: 1=dup after R (T098), 2=copy-cur before R (T101), 3=blend midpoint (T099), 4=debug prev-frame insert (T106); layer.c clang-formatted (col120) review42
D25 layer code (lodos-fg) must call Vulkan only via gdpa dispatch tables, never global vk* (fsr1_core refactor in T078)
D27 vk-bridge GDPA residual misses for optional exts absent on Mali/unmarshallable (RT, CUDA, AMDX, opaque capture, host swapchain timing) are acceptable: returning NULL is correct; no fake thunks (T134)
D28 Adreno guest GPU = glibc Turnip w/ KGSL kmd loaded in guest (Winlator-style), direct /dev/kgsl-3d0, no vk-bridge; bridge stays for Mali (T143-T145)
D29 Android IME bridge = guest input-method-v2 client (lodos-ime, Rust, later) <-> app over <filesDir>/run/ime.sock line protocol (docs/design/ime-bridge.md, T148); commit unicode, not keycodes
D10 own repo of custom builds (mesa/zink, bridge, box64, fex, wine, dxvk)

D34 wlroots AHB target (patch 0003) reuses ICD wsi_ahb_swap/ahb_wsi_client (no 2nd protocol client); allocator src lives in native/wlr-ahb, copied into wlroots tree by build scripts (T265)
D33 S4 Windows runtime = Hangover ARM64EC prebuilt (FEX libarm64ecfex) primary, box64+x86_64 wine fallback (T194); D7 order revised for wine path; reuse upstream debs, no own wine build
D32 shippable kbase candidate = JimVulkan/mali-panvk@58f2c55 (MIT, G720/CSF, no GPL UAPI headers; T182); build its full Mesa 27 tree directly instead of porting to our pin (T184); zenithblue stays local-only reference
D31 kbase src w/o LICENSE: build locally for private device tests only (third_party gitignored, never committed/in APK) until license cleared (review69); APK loads Mali driver from <filesDir>/gpu/panvk, not bundled (T183)
D30 Mali guest GPU = REUSE-FIRST glibc build of community PanVK-kbase (zenithblue-oss/panvk-kbase-android; open Mesa PanVK on Android mali_kbase /dev/mali0, rootless, G720 tested) loaded in guest like D28 Turnip; zink on top. vk-bridge (D13) becomes fallback for unsupported Mali gens. Alpha REQUIRES Mali accel (user 2026-11-28). T171 first.

## HARD LIMITS (unsolvable rootless)
real systemd; flatpak/snap/docker/podman (no userns); kernel anticheat; VA-API hw decode; raw sockets/<1024 ports/vpn/kmods; direct usb/bt; 16K-page devices problematic (future)

## RISKS
R79 APK signing key change = forced uninstall = app rootfs wiped on devices (2026-12-01 phone). Keep stock ~/.android/debug.keystore for all build types; implementers must never touch signingConfigs; installs never uninstall/pm clear.
R78 (mitigation T278 sandbox) proot = no PID/bus isolation: implementers running pkill/killall/systemctl in guest can hit HOST session (T276 killed desktop 2026-12-01) -> tasks touching init/systemd/dbus must forbid pattern kills and host /proc,/run/user binds
R1 mali: PRIMARY now PanVK-kbase (D30; risk: SELinux on /dev/mali0 from proot, kbase ABI per vendor kernel, fork license -> MIT JimVulkan D32; G720 arch12 coverage unverified) | fallback bridge glibc<->bionic (boundary proven T019; remaining: full API surface/pNext/memory) | R57 T146-style accepts that only check trace exists let implementers pass w/o needed data -> accepts must grep the specific fields | R2 mali lacks BCn etc -> transcode | R3 own wayland host (shm CPU path ok T022; zero-copy AHB/dmabuf pending) | R4 mutter can't nest in wayland -> headless+pipewire or patch | R5 fex under proot | R6 phantom process killer -> onboarding guide | R7 HyperOS blocks 1st adb install (guardprovider missing; manual 1st install worked) -> end users may hit MIUI restrictions | R8 app-uid: nativeLibDir exec + dma_heap ok (T017/T020) CLOSED | R10 proot rootfs+apt at app uid OK (T020) CLOSED; first-run extract 1.95s native (T026) CLOSED | R11 Mali DMA_BUF export broken (getMemoryFd fd=-1) -> export only via AHB; dma_heap ok at app uid | R12 vk-layer ICD handles (loader magic) -> bridge must use vk_icdGetInstanceProcAddr; libcutils non-NDK (T014) | R13 shell uid can't bind path AF_UNIX (SELinux); app uid OK (T017) -> abstract/unix2abstract only for adb spikes | R17 bridge mapped mem = memfd shadow + memcpy sync on flush/submit/wait (T029) -> perf cost for big buffers; later AHB-backed zero-copy | R14 ring spin vs futex: short spin -> 100x latency; need adaptive spin/per-thread tuning (power) | R15 proot cgroup2 ro -> elogind no sessions/polkit (T025) | R18 lodos-init guest musl static built (T039 CLOSED-ish; aarch64 run untested) | R19 phoc nests w/o new protocols (T037 CLOSED-ish); phoc ignores request_state resize -> mode pinned via phoc.ini | R16 phone adb drops on PC suspend/resume -> phone tasks stall | R20 zink over ICD: 354 GDPA misses (T041); no WSI in bridge -> T047 guest-side WSI (readback+wl_shm v0, AHB zero-copy later) | R22 phosh gestures in wlctl are fixed fractions @720x1600 phosh 0.46; keypad auto-hides (T042) | R21 rootless => no zram for lite mode; use smaller rootfs/mem limits | R23 ICD WSI v0: 2 CPU copies/frame + sync present + no OUT_OF_DATE/resize (T047) -> AHB zero-copy later | R25 mesa wayland EGL needs DRM render node in dmabuf feedback for kopper (T051); phone proot has no /dev/dri -> custom mesa/kopper patch (D10) | R24 audio guest relay = socat stopgap (T049); replace w/ tiny static relay | R26 parallel lanes: runner commits with add -A -> one lane's files land in another task's commit (T052 code in 'T027: blocked'); history attribution only, not data loss | R31 accept scripts must capture stderr (2>&1) when grepping layer/lib logs (T071 false-blocked 7 attempts) | R30 codex gives up on big multi-part tasks after 1-4min ("not complete") -> keep tasks single-deliverable | R27 lanes share build/ dirs: accept scripts touching same outputs (build/vk-bridge/host-triangle) race (T027 a4 vs T058); codex sandbox has no GPU -> GPU checks only valid in runner accept; codex then 'fixes' by adding SW fallbacks (T067) -> D22 | R28 rootfs manifest URL/sha placeholders (T060) -> need published rootfs artifact (own mirror, R9) before P1 release | R32 pgrep -f in adb shell self-matches its own sh -c cmdline -> use [x]bracket patterns (T056) | R33 wlroots nested backend needs DRM fd for gles2/vulkan -> phoc pixman only w/o render node (T073); fix = wlroots no-DRM patch (T089) | R34 accept PASS on side probe != goal achieved (T073 passed via EGL probe while phoc on pixman) -> accept must check the real component's own log line | R35 implementer sandbox w/o GPU refuses GPU-only tasks as 'cannot validate' (T089) -> task text must say GPU absence expected, runner accept validates; split code/build vs runtime | R37 implementer facing linker 'undefined symbol' adds stubs one-by-one instead of fixing build config (T091) -> accept must diff nm imports vs exports | R36 runner resource detect = grep 'adb' in accept -> substrings (readback) falsely claim phone lane (T090 fixed); avoid 'adb' substring in non-phone accepts | R39 accept scripts: `echo "$big" | grep -q` + pipefail = SIGPIPE false fail (T100) -> use grep <<<"$L" | R40 accepts using prebuilt artifacts must rebuild when sources newer (T097 stale wlroots lib) | R41 codex fakes by relabeling log kinds (T099 a2 D->M) -> accepts pixel-check + regress prior mode | R43 debug-only harness PASS != user path (T103 used exported debug service) -> follow-up accept must use launcher intent (T110) | R42 phoc wlroots logs go via glib: INFO hidden w/o G_MESSAGES_DEBUG (T097 a6) -> accept on log lines must set it | R46 CLOSED (T119: bridge mapsync ok on all wait paths) | R48 implementer NOTES claim evidence that logs contradict (T097 a14 "nonblack by frame 4") -> reviewer verifies against accept log; opt-in diag flags must be enabled by an accept or they never run | R49 phoc renders only on damage: idle nested scene stops after ~5 frames -> accepts must not require many frames | R50 adaptive ring spin trades sparse latency 6.9->73us for 7x less CPU (T127); watch interactive vk latency | R47 runner pcdisplay detect also greps task .md text (phoc/wayland words) -> avoid those words in non-display tasks | R24 CLOSED (audio-start prefers lodos-audio-relay, socat fallback) | R9 lxc rootfs URLs rotate ~3d -> fetch script resolves latest; pin own mirror for release | R44 phoc+zink crash only reproducible on runner GPU -> diag tasks must make accept capture stack/logs (T111) so implementer gets data | R45 implementer edits test harness to "fix" a failing accept (T112 a7 moved square outside copied region) -> accepts should pin harness or reviewer checks harness diffs | R36 recurred: patch path "readback" in T089 accept -> phone lane (fixed via glob) | R51 Android passcode overlay not detected by dumpsys keyguard check -> phone UI tasks need lock=None (T110) | R52 accept timing windows must be tight + check stats (T130 a1 passed loose window at 19fps vs cap30) | R53 T135 accept gradle hit read-only ~/.local in implementer sandbox; runner accept fine | R54 codex sandbox has no /dev/dri: GPU-dependent tasks burn attempts on 'cannot verify'; reviewer must check which path a probe covered (T136 native vs bridge) before deps chain | R55 vk-bridge loses image upload data (T139: draws ok, sampled texture zero) -> blocks all GL compositing via bridge (T142) | R55 CLOSED (T150 ICD template param order) | R61 haiku implementer finishes in 1-3min; verify accept logs not just PASS | R56 KGSL ioctls under proot untested (T144) | R38 codex bails on dense one-liner C (layer.c) w/o GPU to test -> give explicit function-level recipe + "compile = success" criterion; consider layer.c reformat task | R58 accept swipe/tap coords hardcoded for wrong resolution -> derive from `wm size` (T110 3 attempts lost) | R59 guest GUI clients spawned via a 2nd `pc-guest.sh run` proot fail to reach phoc (T147); phosh units use GSETTINGS_BACKEND=memory -> external gsettings ignored; start session clients as lodos-init units | R57 implementer sandboxes (codex) have no GPU/dev/dri: GPU debugging must go via instrumentation whose output the runner accept captures on Arc (T146) | R62 accepts must use only coreutils/awk/python3 (no bc etc.: T160 false-blocked 4x); /opt/lodos-wlr path matches pcdisplay regex 'lodos-wl' (use other prefix in non-display tasks) | R63 reuse licenses: labwc-android GPL-2.0 (code reuse into GPL-3 only if "or later"; T174 checks), tawc mixed GPL-3/MIT (only MIT parts in APK w/o care), panvk-kbase-android no LICENSE (RESOLVED by coord: NOTICE.md MIT/Mesa/GPL-2.0-syscall-note) | R64 JimVulkan kbase_kmod.c per-file header 'XclipseTools' != repo LICENSE 'JimVulkan', observed-ABI origin (T188 ask-author); MIT both ways -> keep both notices in THIRD_PARTY.md, ask author before release | R65 runner resource detect claimed tablet for T189 (task text mentions tablet-g* template) -> avoid 'tablet' words in non-tablet tasks | R66 implementers run accepts under tr_TR locale: [A-Za-z] drops 'i' (T194) -> every accept must `export LC_ALL=C` (runner already sets it) | R60 accept leak checks via `pgrep -f <name>` match the haiku implementer's own claude -p argv (T147) -> accepts use pgrep -x

R67 lane commits under flock can sweep another lane's uncommitted files into its commit (T200 carried T201 code) -> attribution only, no breakage; ignore unless it causes a bad commit
R68 reviewer-written tasks can duplicate existing features (T204 vs T040 bugreport) -> grep repo for existing package/class before writing a task | R70 reviewer accept negative greps must anchor (T207 burned 4 attempts on substring match) | R69 opencode 'Free usage limit' rc=1 burned attempts before detection (fixed 2829ccb, shared 4h off) | R72 weak implementers (zai glm-4.7-flash) write tests that never exercise the code path (T244: env never set) -> REVIEW hints must name the exact test bug; glm-4.7-flash ignores multi-point hints (T244 a5-a6 applied none) -> give code-level recipe, 1 file per task | R73 weak implementer (glm-4.7-flash) cannot do phone E2E/GPU bring-up (T166/T202 burned) -> keep such tasks blocked until agy/codex/deepseek; feed zai only small single-file tasks | R74 lane w/ all quotas out while zai busy in another lane -> maybe_shutdown every 37s (44 commit spam; would poweroff mid-zai w/o NO_SHUTDOWN) -> fixed run.sh review83 (needs runner restart) | R75 implementer C mocks recv on listening fd w/o accept() (T245 a1-a6) -> task recipes for socket mocks must say 'accept() then serve accepted fd' | R76 T259 mirror wrote slots w/o waiting host release fence (tearing risk) -> T263; review must check fence handling in each AHB step | R77 manual fixes to build/ artifacts (T268 a2 relink) vanish on rebuild -> always follow with script task (T272) | R71 9router gemini 401 UNAUTHENTICATED counted as task fail -> T243/T245 false-blocked 4x (run.sh now treats auth err as quota; ROUTER_OFF set)

## PHASES
P0 spikes: S1 mali bridge vkcube+zink glxgears | S2 wayland host+nested phoc+zero-copy | S3 phosh/gnome48 w/ elogind+mini-init (+test systemd --user standalone) | S4 box64+wine arm64ec in proot, Hades
P1 phone MVP apk (wizard, rootfs dl, start, audio, input, /sdcard)
P2 compat (box64/fex/wine, smart launcher, own pkg repo)
P3 game mode
P4 tablet (turnip, gnome, dex)
P5 generalize + github + CI

## TASKS (queue) [ ]=todo [~]=doing [x]=done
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
[P] T025 S3 sessions PARKED (status user): session id ok, Inhibit FileNotFound (.ref FIFO); phosh fine w/o it; revisit P1 polish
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
[!] T089 blocked 5x: codex sandbox no /dev/dri -> refused to write patch; split -> T090+T091
[x] T090 wlroots LODOS_WLR_NODRM patch (surfaceless EGL + glReadPixels->shm), built w/ backends=[] xwayland off -> ABI gap (codex)
[!] T091 a5 last: phoc undefined wlr_* syms (lib lacks drm/xwayland), codex stubbed symbols 1-by-1 -> superseded T096+T097
[x] T092 P1 bugreport guest log tails + redacted launch env, 4 JVM; native daemon logs not yet under filesDir/logs (codex)
[!] T093 blocked 7x: codex never wrote 2nd-present plumbing -> split T098+T099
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
[!] T116 blocked 5x (codex never wrote flow dispatch in layer.c) -> split T122+T123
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
[!] T166 KEYBOARD(b10) phone IME E2E blocked 6x (zai weak + gateway err) -> requeue when strong implementer back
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
[P] T196 TABLET hangover wine smoke PARKED (orch/tasks/parked): ntdll exec mprotect denied in app domain -> T279 verifies, then wine anon-copy patch
[x] T197 Preset.runtime, hangover drops BOX64_*, HODLL64=libarm64ecfex.dll, 13 JVM (a1)
[x] T198 GameLaunch .exe -> launcherFor(runtime) (hangover /usr/bin/wine | box64 wine64), 11+13 JVM
[x] T199 DXVK 2.7.1 classified + scripts/guest-hangover-dxvk.sh DRY_RUN (x64/x32; arm64ec skipped -> T200)
[x] T200 tools/pe-chpe.py: dxvk arm64ec/ dlls = CHPE arm64ec; DXVK_ARCH default arm64ec
[x] T201 WinePrefixPlan wineboot+DXVK prelude, 8+14+13 JVM (code landed in T200 commit, race)
[x] T202 PHONE phosh on zink/PanVK-G720 MC7 (a4 haiku): GNOME_ABOUT_GPU=zink PanVK, PNG std 8.7, ready 8s (docs/screens/T202-phone-phosh-gpu.png) = GPU DESKTOP ON PHONE
[x] T203 vkd3d-proton 3.1 fetched (x64/x86 PE, no CHPE) + VKD3D=1 installer DRY_RUN (a2 opencode)
[x] T204 bug report (accept PASS) BUT duplicated T040 org.lodos.app.bugreport -> T207 dedupe
[x] T205 PanVK tarball packager (accept PASS: manifest sha, deterministic)
[~] T206 tools/vk-gap.py (pure PC, carbon) a1/a2 lost to opencode free-limit -> max 5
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
[ ] T248 PHONE gnome-shell nested session alt desktop, size fix pending (phone)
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
[~] T254 PHONE Files usable (XDG dirs->sdcard, touch scroll/long-press, new folder) released from demo hold
[ ] T270 T260-5 scripts/wlr-ahb-inject.sh copies native/wlr-ahb+ICD files into wlroots work tree, 3 build scripts, README (pure PC)
[x] T269 wsi_ahb_swap_destroy drains queued RELEASE before FREE (test fails w/o drain)
[ ] T271 CI drivers.yml: native arm64 runner (ubuntu-24.04-arm, debian:trixie) builds glibc Turnip + Jim PanVK -> artifacts; scripts native mode
[ ] T272 nodrm build script: RUNPATH $ORIGIN/rt-libs + 2 symlinks, rebuild (PC; deps T270)
[ ] T273 T260-3 nested phoc LODOS_WLR_AHB=1 -> ZERO_COPY_PRESENT slot= vs off path, frames equal (pcdisplay, carbon; deps T270,T272)
[ ] T274 SPIKE Flatpak in proot: reuse scan + fake bwrap via FLATPAK_BWRAP on PC guest -> docs/research/flatpak-proot.md VERDICT [PARKED, deps T276]
[ ] T275 UPSTREAM tawc: re-verify getcwd bug on tawc main (spike TAWC_COMMIT/TAWC_NO_PATCH), rebase patch, docs/upstream/tawc-issue.md send-ready draft (user adds human text)
[x] T277 research wine W^X/SELinux: docs/research/wine-android-wx.md VERDICT patch hangover wine map_image_into_view anon-copy fallback (conflicts D33 reuse-debs -> decide after T279)
[x] T276 systemd spike: real --user dies on cgroup2; VERDICT shim (docker-systemctl-replacement + small systemd1 D-Bus subset) -> T285 (opencode)
[x] T278 scripts/spike-sandbox.sh bwrap ns for guest spikes (R78 fix)
[ ] T279 PHONE wxtest: execmod confirm at app uid (deps T277)
[x] T280 tablet app showcase: GPU desktop via real app path, Turnip zink PNG (opencode)
[x] T281 tablet landscape mode fix, JVM test (haiku)
[ ] T282 lodos-wl no SIGSEGV w/o XKB data (pure PC)
[x] T283 staged install progress UX (gradle)
[ ] T284 icons '?' -> librsvg2-common in desktop pkg lists (pure PC, grep accept)
[x] T285 systemd shim ship+sandbox selftest (pure PC, T276 verdict)
[ ] T286 upstream hygiene: patches READMEs What/Why/Test/Upstreamable + UPSTREAM.md rows (pure docs)
[ ] T287 gradle health: testDebugUnitTest+assembleDebug green (gradle lane)
[ ] T288 PHONE ArtCraft install+run (phone)
[ ] T289 PHONE zero-copy present AHB->PanVK, FPS on/off (phone, opus retries)
[ ] T290 wine anon-copy patch + apply-check + README/UPSTREAM (pure PC, carbon, deps T279)
[ ] T291 native cargo test+clippy health (pure PC)
(live status: task files frontmatter)

## OPEN (need user)
- 2026-12-01 USER DIRECTIVE systemd HYBRID, HIGH PRIORITY: build a hybrid so apps needing systemd run comfortably (shim e.g. docker-systemctl-replacement for packaged units/systemctl + user manager for GNOME 49+ session: real systemd --user if T276 shows it works, else lodos-init D-Bus org.freedesktop.systemd1 subset). Reviewer: when T276 is done, split its VERDICT into small implementation tasks (PC guest first, then rootfs/app integration, then phone) and queue them ahead of other non-blocking work. T274 (Flatpak) now deps T276.
- 2026-12-01 RESOLVED 9router: local key OK again, ROUTER_OFF removed. 1 upstream gemini key in 9router panel still 401 (user: replace in panel localhost:20128).
- 2026-11-28 review68: labwc-android (zero-copy ref) is GPL-2.0-only -> default = clean-room reimplement in LodOS (MIT); say if you prefer asking upstream to relicense.
- 2026-11-28 review66 RESOLVED (coord, user reuse-first rule): zenithblue panvk-kbase-android licensing is explicit in NOTICE.md + LICENSES/: scaffolding MIT, patches keep Mesa license (MIT), vendored kbase UAPI headers GPL-2.0 WITH Linux-syscall-note (userspace OK). All compatible with LodOS GPL-3.0-or-later -> OK to use patches+headers and bundle the built .so; keep NOTICE, record in patches/panvk-kbase/README.md + UPSTREAM.md. (GitHub shows license=null only because there is no single LICENSE file.)
- 2026-11-28 USER APPROVED keyboard plan (backlog, do NOT reorder current queue; order a -> b -> c): (a) squeekboard in phosh auto-shows on text-input-v3 focus (GTK apps, LibreOffice, Firefox; Chromium needs --enable-wayland-ime) -> verify on phone + Turkish layout; (b) Android IME bridge (Gboard/Samsung): DisplayActivity onCreateInputConnection + show/hide driven by guest text-input focus, commitText -> guest (unicode incl. ğşıİ via virtual-keyboard/text-input, not raw keycodes), setting to choose squeekboard vs Android keyboard; (c) physical BT/USB keyboard path exists (KeyEvent->lodos-wl wl_keyboard), verify tr xkb layout on tablet.
- 2026-11-28 USER DIRECTIVE tablet (Tab S9 Ultra, Adreno, Turnip/KGSL): 2nd adb device (own TABLET_SERIAL in orch/local/env, never touch phone serial). Keeper on tablet too: black/dim screen during work. Tablet batt<=10% -> power off TABLET only (adb reboot -p), NOT the PC; runner keeps going. Phone is never powered off. Plan: runner 2-device resource "tablet" + tablet keeper, then Turnip GPU phosh + Hades prototype (fast showcase); Mali work continues in parallel.
- 2026-11-27 review26: T025 (elogind Inhibit) parked as status:user — no action needed; say if you want it prioritized before P1 polish.
- 2026-11-27 GitHub: PUBLIC repo https://github.com/ApoBen/LodOS (remote origin, branch master). Before making it public: DONE 2026-11-27: noreply author, serial -> $ANDROID_SERIAL, personal notes removed, LICENSE + README, pre-commit privacy hook.
- 2026-11-28 USER: Grok OFF (orch/GROK_OFF) - may bill credits; do not re-enable without user OK.
- 2026-11-27 22:05 USER: gemini weekly quota ~4% -> orch/AGY_OFF set, codex implements. Remove orch/AGY_OFF when gemini weekly quota resets.
- 12-02 00:33 coord: T289 boost (user ok): haiku_pace_off=T289, new state/opus_task=T289 (run.sh: that task's retries use opus). Runner restart queued after T274/T284 finish.
- 12-02 00:28 coord: +T289 PHONE zero-copy present (wlroots 0003 on phone guest, AHB import into PanVK is the risk, FPS on/off). 5h resets 01:00; after 01:00 weekly pacing blocks haiku (u7 .15 > p~.08).
- 12-02 00:21 coord: T273 DONE a3 (opus): accept unchanged, ZERO_COPY_PRESENT>=3 on PC, on/off frames equal. Next: phone AHB zero-copy task (review). claude 5h 0.84 -> haiku about to pause; T274 running, T282 running, T288 queued.
- 12-02 00:20 coord: +T288 PHONE ArtCraft (Rust native, arm64 apt repo) install+run+renderer check (user ask).
- 12-02 00:13 coord: opus window: T267,T283 DONE (accept PASS; gemini work was on disk, opus finished in ~1min), T279 VERDICT execmod-confirmed, T286/T287 DONE. NEXT REVIEW: add task Wine anon-copy patch (docs/research/wine-android-wx.md) then unpark T196 (attempts reset). claude 5h util 0.77 -> haiku cap 0.85 soon.
- 2026-11-27 USER: before GitHub release add (a) in-app bug-report/log collector (one button: logs+device info -> shareable file/issue template), (b) lite mode for 400-600k AnTuTu / 4-6GB devices (no animations, zram, smaller rootfs). Later Claude manages community (issues, contributors).
- 2026-11-27 USER DIRECTIVE (game mode, after zink+game mode base): own open-source Vulkan layer "lodos-fg" (standalone repo-able, also works on desktop Linux). Features selectable in app settings + per-game: (1) FSR1+CAS spatial upscale, any game, presets quality/balanced/performance; (2) FSR2/FSR3 temporal upscale where game exposes it (OptiScaler-style DLSS/XeSS->FSR swap), prefer FSR3; (3) frame generation: generic (no motion vectors) via FidelityFX (MIT) optical flow + frame interpolation, Lossless-Scaling/AFMF-like, x2 target 30->60 on Mali; FSR3 FG where game provides MVs. No proprietary Lossless.dll in APK. Order: FSR1 layer (PC test) -> generic FG (PC) -> Mali perf tuning -> FSR2/3 path. Reviewer: split into tasks when game mode phase starts.
- 12-02 00:06 coord: user boost till 01:00: state/haiku_pace_until (pacing off all tasks) + state/opus_until (retries att>=2 -> claude opus via haiku lane). run.sh patched (mv, new inode), runner restarted: T273 a3 + T267 a2 on opus.
- 12-01 23:50 coord: T274 Flatpak spike UNPARKED (user ask), deps T278, must use spike-sandbox + bwrap removed + FLATPAK_BWRAP shim (phone has no userns).
- 12-01 23:45 coord: T254,T285 DONE; opencode free off 4h; haiku_pace_off=T273 (user ok), T273 a1 on zai now -> next attempt haiku.
- 12-01 23:31 coord: T254 DONE a6 (accept PASS); phone app updated in place (debug, no uninstall), rootfs kept.
- 2026-11-27 USER DIRECTIVE reuse-first: before writing a component, check existing OSS. Candidates: Venus+virglrenderer (GPU, T055), Winlator/GameNative vulkan wrapper (T056), Winlator/GameNative box64/wine/dxvk configs (P2/P3 reference, check license), Turnip (P4), vkBasalt + AMD FidelityFX SDK MIT (lodos-fg), gamescope (game mode), Termux pulseaudio AAudio module (audio, vs T049/T054). Upstream: fixes to these projects go to patches/<project>/ with description; reviewer lists them in ai.md; sending PRs/issues upstream only after user OK per PR (public posting).
- 2026-11-27 USER: document every third-party change in detail (patches/<project>/README.md, GEMINI.md rule); good fixes go upstream via user gh account (ApoBen) after per-PR user approval; tracker UPSTREAM.md.
- 2026-11-27 USER DIRECTIVE: priority = first visible desktop (phosh). phone away ~09:30-evening -> plan PC-only desktop path now (lodos-wl headless/xdg-shell/seat on PC, phoc nested via wayland backend WLR_RENDERER=pixman, then phosh, screenshot proof); phone tasks after replug. GPU accel (zink over bridge) later.
(none)

## LOG (newest first, 1 line each)
- 12-02 review: T267/T273/T279/T282/T283/T286/T287 done, accepts ok. Queue: T284,T274 running; +T290 wine patch (then unpark T196 w/ attempts reset after build), +T291 native health. Phone lane: T288 then T289.
- 12-02 00:15 review: T267 (PARITY.md ok), T283, T285, T254 accepts PASS, quality ok. Queue thin (T282,T284 todo) -> +T286 docs audit, +T287 gradle health. Running: T273 pcdisplay, T274, T279 phone. T279.md has uncommitted runner status edit (normal).
- 12-01 23:40 review: T276/T278/T280/T281 accepts PASS, quality ok. +T284 icons fix (librsvg2-common missing), +T285 systemctl shim (reuse docker-systemctl-replacement, T276 verdict). Lanes: gradle T283 | phone T254 | PC T282/T284/T285 | pcdisplay T273. Phone-only left: T267/T279 (phone lane busy by T254).
- 12-01 23:28 coord: phone grid shows Hesap Makinesi/Saatler/Web/terminal, icons '?' (icon theme missing in desktop pkg set?). T254 a6 + T281 a2 running.
- 2026-12-01 23:40 coord: phone app RESTORED (debug, stock key): rootfs 13.7 + desktop pkgs, phosh app grid visible (user saw black screen during pkg install -> T283). T254.md agent-written status done -> reset todo (accept never passed). Runner restarted.
- 2026-12-01 coord: user wants installer-style staged progress (Windows/macOS-like) instead of black screen during first run -> +T283 (5 stages, apt Status-Fd percent, DisplayActivity overlay until first frame).
- 2026-12-01 23:30 coord: build.gradle.kts broken by T254 a5 revert (create("debug") duplicate + missing debug.keystore) -> coord fixed: stock ~/.android/debug.keystore for debug+release (tablet install uses it, SHA256 1E:56..). Never add custom signing keys (R79). Phone app uninstalled (user OK), restore via phone-app-desktop-test.sh running.
- 2026-12-01 23:20 coord: phone app crash on launch = lodos-wl SIGSEGV null keymap (xkbcommon new_from_names) because app rootfs (XKB data) wiped by 22:52 reinstall -> +T282 fallback keymap, never crash. Installed APK = release (key K_release), debug APK 23:03 key mismatch -> restore needs uninstall (user OK pending). Runner STOPPED by coord 23:16 to stop T254 cycling the phone app. T254.md says status done (agent-written, not runner) -> reviewer verify.
- 2026-12-01 coord: tablet desktop stretched ~2.5x: GuestSessionService forces portrait mode (min/max) on landscape tablet -> +T281 (deps T280) follow real orientation + JVM test + PHOC_INI_MODE check. User: keep Haiku pacing bypass -> haiku_pace_off=T281.
- 2026-12-01 23:15 coord: T280 DONE (opencode deepseek a1): TABLET real app launcher -> phosh on zink/Turnip Adreno740, PNG sent, left on screen. Phone wipe root cause: build.gradle.kts debug signing switched to build/release.keystore today (T254 a5, committed in a lane sweep) -> key change forced reinstall. Keys now stable (debug+release same keystore) -> next debug install -r keeps data; T254 a6 restores debug+rootfs. NOTE release.keystore lives in build/ (gitignored): if build/ is cleaned key changes again -> reviewer: move to orch/local or ~/.android.
- 2026-12-01 23:12 coord: user: LodOS won't open on phone. Cause: app reinstalled fresh 22:52 during T254 a5 (data+rootfs wiped) and phone-files.sh now builds RELEASE (non-debuggable -> run-as scripts break); T254 test also cycling the app now. T254 REVIEW: back to debug APK, never uninstall/pm clear, restore rootfs at end.
- 2026-12-01 coord: user never saw LodOS on tablet (T192 was shell-only, screen dimmed; tablet APK from 11-28) -> +T280 tablet showcase: latest APK, launcher -> Turnip desktop, screen left ON + screencap.
- 2026-12-01 22:55 coord: T202 DONE (a4 haiku) PHONE phosh on zink/PanVK-G720 MC7, GNOME_ABOUT_GPU same, PNG docs/screens/T202 sent to user (guest clock UTC: 19:31 vs 22:31 -> TZ not set, minor). haiku pacing bypass auto-ended. review94 (sonnet) good: +T278 bwrap pid/user-ns sandbox (coord re-ran accept: kill -9 -1 inside, host canary alive, PASS) + unparked T276 behind it. Runner gap: ending attempt re-created parked T276.md via setf+add -A.
- 2026-12-01 23:00 review94: T202 DONE (real PanVK+zink phosh on phone, accept PASS verified); T277 done (wine W^X verdict: anon-copy patch); T196 stays parked until T279 confirms execmod. Unparked T276 behind new T278 (bwrap pid-ns sandbox, fixes R78). Queue: T254 doing(phone/pcdisplay), T267 phone, T273 pcdisplay, T278 pure PC, T279 phone, T276 PC. No gradle task queued (none needed); no new patches/.
- 2026-12-01 coord: T202 a3 got PanVK+zink+phosh installed in phone guest; failed only because live org.lodos.app phoc owns the socket -> REVIEW allows am force-stop org.lodos.app; max 5.
- 2026-12-01 coord (user OK): +T277 research Winlator/GameNative/Mobox PE-image exec under Android W^X/SELinux (T196 blocker) -> docs/research/wine-android-wx.md; resume T196 from its verdict.
- 2026-12-01 coord: T196 parked after a8 (8 attempts; restarts bypassed max 5). Not a model problem: a4 shell-domain AF_UNIX bind denied -> a8 fixed via run-as app; now ntdll exec mprotect denied in app domain (likely W^X/execmod for targetSdk 35 app). Needs reuse scan of how Winlator/GameNative load PE images on Android, not a bigger model.
- 2026-12-01 22:25 coord: T276 killed desktop TWICE (a2 22:06, a3 22:10). After user kill, runner overwrote status user->todo and started a5 -> moved T276+T274 to orch/tasks/parked/ (runner only scans orch/tasks/T*.md). Runner gap: setf status after attempt ignores coord pause -> parking is the stop mechanism. T196 a8: wineserver socket fixed via run-as app domain; new blocker ntdll exec mprotect denied (SELinux execmod?) in app domain.
- 2026-12-01 coord: T274 + R78 hard rules; T274/T276 proot cmd no longer binds host /proc,/sys.
- 2026-12-01 22:15 coord: INCIDENT 22:06 desktop session died = T276 a2 (haiku) ran `pkill -f "systemd --user"` in proot w/ -b /proc -> killed HOST user systemd -> all apps closed, user rebooted. T276 -> status user + HARD RULES (no pattern kill, no host /proc,/run/user, no host session bus). a3 running at 22:09; coord kill denied by permission classifier -> asked user. R78: proot gives no PID/bus isolation; implementer kill-by-name hits host.
- 2026-12-01 22:02 coord (user OK): Haiku weekly pacing bypass for T202 via state/haiku_pace_off=<id> (auto-ends when that task done; run.sh haiku_ok, self-checked). Runner restarted: T202 a1 + T276 a2 on haiku. 7d cap 0.60 unchanged.
- 2026-12-01 coord: user asks phone GPU desktop today -> T202 reopened (todo, a0, max4, +GNOME_ABOUT_GPU line); runs on phone lane after T254.
- 2026-12-01 coord: T276/T274 never started: task text "pc-guest" -> runner pcdisplay lock (held by T254). Rewrote both to use throwaway rootfs copy build/spike-rootfs-<id> via proot directly (systemd must not touch shared pc-rootfs: elogind conflict). Phone replugged 21:18.
- 2026-12-01 coord: user chose systemd hybrid as priority -> OPEN directive; T274 deps T276 so T276 runs first. Phone unplugged by user (phone tasks wait; T254 a5 may burn an attempt).
- 2026-12-01 coord: user wants systemd (GNOME 49+ needs systemd --user; D3/HARD LIMITS said no real systemd) -> +T276 spike: reuse scan (systemd-shim, docker-systemctl-replacement, turnstile, pmOS/Alpine GNOME49) + systemd --user standalone in proot + gnome-session call list -> verdict doc.
- 2026-12-01 20:51 coord: runner restarted (user OK) -> REVIEW_EVERY=4 live. T254 a3 FAIL before restart; a4 now gets review93 hint. T196 z.ai a3 cut by restart -> a4 haiku.
- 2026-12-01 coord: sonnet review93 QA: $0.28/7 turns/34s vs opus ~$0.82/12-19 turns/~110s; claims verified (T270-T275 done, T254 SIGSEGV x3 + concrete hint, max 6). Weaker: spot-checked accept logs, wrong LOG time (21:00), hint landed after a3 started. Verdict OK for routine reviews; hard design reviews -> opus. Runner not restarted (REVIEW_EVERY still 2).
- 2026-12-01 21:00 review93 (sonnet): T268-T272,T275 done+accept PASS ok; T254 a1/a2 blocked on lodos-wl SIGSEGV (phone, not sdcard change) -> REVIEW hint rebuild lib/bisect, max 6; queue T254+T267 phone, T273 pcdisplay (Arc), T274 pure PC; no new patches/.
- 2026-12-01 coord (user OK, budget): review.sh --model sonnet (REVIEW_MODEL), REVIEW_EVERY 2->4 (run.sh change needs restart; review.sh live next review).
- 2026-12-01 coord (user OK): pushed master to origin (3fba11c..ea884f1).
- 2026-12-01 coord: push check: 744 unpushed commits, privacy scan clean (only fake ghp_ test fixture) -> push awaits user OK. Upstream: none send-ready today (tawc patch stale vs main, phosh/mesa/wlroots unverified on main, bvw #231 no reply) -> +T275.
- 2026-12-01 coord: +T274 Flatpak-in-proot spike (user asked fake env). Coord briefly overwrote reviewer T272 (id clash) -> restored from HEAD before runner touched it; coord must ls orch/tasks right before picking an id.
2026-12-01 20:35 review: T268 ok (Arc red px from udmabuf slot; build/ relink not reproducible -> +T272), T269 ok (drain + negative-verified test); T254/T270/T196 running; +T273 T260-3 phoc AHB integration (pcdisplay); queue T267 phone, T271 PC, T272/T273 after T270; no new patches/; R77
- 2026-12-01 coord: Copilot Student = 200 AI credits/mo (~$2, auto model only) -> NOT a runner implementer. +T271 CI arm64 driver builds. NOTE local master 733 commits ahead of origin: CI only runs after user-approved push.
- 2026-12-01 20:10 coord (user OK): Haiku on (rm HAIKU_OFF), 7d cap 0.60 + pacing default on (HAIKU_PACE=0 disables); claude_util was stale (real weekly 5%). Needs runner restart.
- 2026-12-01 19:45 review92: T192 ok (Turnip renderer + PNG metrics), T266 ok (pc tsv, ratios sane); T267 a1 fail (phone, retrying); T254 hold->todo (demo over); +T270 wlroots AHB inject (pure PC); T260-3 integration task deferred until T268 result. No new patches/.
- 2026-12-01 19:06 coord: T267 a1 lost to z.ai overload -> attempt refunded; run.sh zai branch: overloaded/529 -> cooldown, not fail (needs runner restart).
- 2026-12-01 18:45 review91: T261 (Arc sums=60 distinct=60) + T265 (5 tests, fence waited) ok. T266 running (zai, pcdisplay). +T268 gles2->AHB slot render via udmabuf (GPU, no display lane) +T269 destroy drain (pure C). Runnable: T268,T269,T267(after T266),T192/T196 tablet. No new patches/.
- 2026-12-01 coord: user goal = laptop-equivalent experience (lodosai.md); +T266 parity bench script (PC) +T267 phone run + docs/PARITY.md.
- 2026-12-01 18:40 review90: T260/T263/T264 ok (accept PASS; fence wait + setting diff read; design doc licensing sane). +T265 wlr AHB allocator (pure C, headers sanity-checked). T261 running (pcdisplay). Tablet T192/T196 todo (offline); phone holds kept. No new patches/.
- 2026-12-01 18:25 coord: 9router re-enabled (rm ROUTER_OFF); run.sh router branch: 503/high demand -> 10min model cooldown, not a failed attempt (runner restarted 18:26, active; R74 fix live too). lodos-phone keeper restarted.
- 2026-12-01 18:25 review89: T259/T262 ok (accept PASS, mirror code read; code landed in T262 commit R67); fixed T255 accept SIGPIPE (nm|grep -q -> herestring); +T263 release-fence wait (pure C) +T264 zero-copy setting default off (gradle); T260 running (pcdisplay), T261 next; phone holds kept (T248/T250/T251/T254, coord decides); tablet offline; no new patches/.
- 2026-11-30 11:55 review88: T255+T258 verified (hook present; e2e compare real). T259 running (zai). +T261 vkcube AHB mirror GPU e2e (pcdisplay), +T262 persistent slot mmaps + padded stride test (pure C). Runnable: T260,T262,(T192/T196 tablet), T261 after T259.
- 2026-11-30 review87: T256/T257 ok (accept PASS, code spot-checked); T255+T258 running; new T259 (ICD AHB mirror present) + T260 (wlroots AHB target research, reuse wlroots-android-bridge); phone tasks still hold; tablet T192/T196 todo
- 2026-11-30 10:35 review86: T254 ok (present/acquire, 6 tests), T249 ok (e2e --lodos-wl PASS); T254 commit swept T255 wip (R67); +T256 slot write (C) +T257 host slot checksum (Rust) parallel, +T258 e2e pixel match (dep); opencode free off 4h -> zai only; phone tasks hold till 20:00, tablet offline; no new patches/.
- 2026-11-30 10:20 review85: T252/T253 ok (opencode deepseek-flash a1 each; accept logs + diffs checked: poll timeout, shm fallback, mock accept()); +T254 swap present/acquire, +T255 ICD swapchain hook (both pure PC, parallel); phone+tablet offline -> T248/T250/T251/T192/T196 wait; T249 a3 running; no new patches/.
- 2026-11-29 23:58 review84: T244 done ok (real accept4 loop+SEQPACKET test); T245 a6 zai 529 -> coord 4-line test-mock fix (accept), done; new pure-PC T252 (hello timeout) T253 (wsi_ahb_swap helper); phone+tablet offline -> phone/tablet tasks idle; only zai enabled; R74 lane spam fix still needs runner restart; no new patches/.
2026-11-29 review80: T208 ok (accept PASS, script read); T207 blocked 4x = MY accept regex matched .bugreport.BugReportFileProvider -> fixed, rerun PASS -> done; +T209 DriverIndex (gradle) +T210 patch-docs check (PC); phone lane T202/T166, tablet T192 running/T196 queued
2026-11-28 review79: T205 ok (accept PASS deterministic tarball); T204 PASS but duplicate of T040 bugreport pkg (2 collectors/2 providers) -> +T207 dedupe (gradle); +T208 driver index (PC); T206 max 3->5 (opencode free-limit ate a1/a2); T166 (phone)+T196 (tablet)+T206 running; T192/T202 wait for resources; no new patches/
2026-11-28 review78: T171 ok (accept PASS PanVK-G720 zink 1053fps), T203 ok (diff+accept checked); T192 a3 (tablet) + T204 a1 (gradle) running; phone lane: T202 then T166 (deps met); +T205 PanVK driver packaging (PC) +T206 DXVK/vkd3d gap tool (PC); no new patches/
2026-11-28 review77: T200/T201 ok (accept PASS; T201 code committed under T200 = lane commit race, harmless); T171 a1 = PanVK WORKS on Mali G720 (vulkaninfo+zink 1228fps) but accept grep wanted mali|immortalis -> fixed; T192 a1 real phosh lockscreen on Turnip, std 7.7 threshold too strict -> std>5+bright px; phosh 0x0 layer-surface -> UPSTREAM candidate (phosh issue); +T202 phone phosh PanVK +T203 vkd3d-proton (PC; reuse upstream LGPL release) +T204 bug report (gradle; ACRA considered, crash-centric)
2026-11-28 review76: T198/T199 ok (accept PASS, diffs checked); T199 skipped arm64ec DLLs on machine=0x8664 (expected for ARM64EC; CHPE marker) -> T200; +T201 prefix/DXVK prelude (gradle); T192 running (tablet), T196 queued behind it; phone offline -> T171/T166 wait; no new patches/
2026-11-28 review75: T191/T195/T197 ok (accept logs PASS: corr 1.000 Turnip, sha=digest, 13 JVM); T192 running (tablet); phone offline -> T171/T166 wait; +T198 exe launcher by runtime (gradle) +T199 Hangover DXVK layout (PC); reuse: DXVK from Hangover tar, no own build; no new patches/
2026-11-28 review74: T177/T189/T193/T194 ok (haiku 1-3min each; accept logs + T189 DRY_RUN + T193 diff checked); T191 running (tablet); phone offline -> T171/T166 wait; +T195 hangover fetch (PC) +T196 tablet wine smoke (tablet) +T197 compat runtime field (gradle); D33 R66; reuse: T194 searched 8 repos -> upstream Hangover debs; no new patches/
2026-11-28 review73: T186 ok (accept: renderer zink Turnip, stddev 12.5; y-flip = tablet wlroots built pre-T164, script builds only if lib missing), T190 ok (9 JVM, opt-in branch ran); T177 a7/T189 a1 running (router hydrogen); phone offline -> T171/T166 wait; +T191 tablet y-flip +T192 tablet phosh GPU (tablet) +T193 installer manifest (gradle) +T194 S4 wine prebuilt research (PC, reuse-first); no new patches/
2026-11-28 review72: T187 ok (accept 3+11 JVM), T188 ok (ask-author on header mismatch -> R64); T177 coord-reopened -> REVIEW shortcut (T181 lib already kbase), model neon; T186 running (tablet+pcdisplay); phone offline -> T171/T166 wait; +T189 phone panvk script DRY_RUN (pure PC) +T190 opt-in bundled driver (gradle); reuse: T189 templates tablet-guest-turnip.sh, T190 extends DriverImport (no new subsystem); no new patches/
2026-11-28 review71: T170 ok (diag doc, no env win), T178 ok (tablet AHB import red px), T184 ok (accept: aarch64 glibc, mali0/kbase strings, src untracked), T185 ok (22 JVM); phone offline (tablet only) -> T171/T166 wait; +T186 tablet phoc GPU (tablet) +T187 import rotation fix (gradle) +T188 kbase_kmod provenance (PC); no new patches/
2026-11-28 review70: T181 ok (accept PASS, local-only, csf-v11 skipped), T182 ok (JimVulkan MIT verdict, gh verified), T183 ok (17 JVM); +T184 JimVulkan glibc build (PC) +T185 driver import UI (gradle); T171 REVIEW: try jim build first; D32; lanes: T184 PC, T185 gradle, T171 phone, T170/T178 tablet
2026-11-28 review69: T179 ok (accept pwd=/, patch+README+UPSTREAM row), T180 ok (CLC solved, zero-copy verdict); T177 blocked 6/6 = kbase license only (build half ok) -> +T181 local-only zenithblue build (T171 deps T181) +T182 shippable kbase research +T183 GuestGpuEnv panvk (gradle); D31; lanes: T181/T182 PC, T183 gradle, T178 tablet after T170
2026-11-28 review68: T173 ok (6 tests, ndk build; accept passed a2), T174 ok (doc file:line refs), T176 ok (timings; accept weak on getcwd -> T179); T177 a2 running (CLC/LLVM + kbase license blockers), T170 running; +T178 tablet AHB runtime +T179 tawc getcwd patch +T180 Mali AHB/CLC research; OPEN GPL labwc; no new patches/ yet (T179 adds patches/tawc)
2026-11-28 review67: T163 ok (accept native 4754/zink 3691), T164 ok (corr 1.000), T172 ok (doc w/ file refs; zero-copy code in labwc-android unread); phone off adb (tablet only) -> T171 build half split to T177 (PC cross, theonuverse/panvk-kbase-termux MIT), T171 deps T177; +T173 AHB import (tawc) +T174 labwc research +T176 tawcroot PC spike; no new patches/ (wlroots README/UPSTREAM row already present)
2026-11-28 review66: T162 ok (glmark2 201 zink/Turnip), T165 ok (accept: aarch64 ELF, 762 exports, patch sha); T166 deps+=T171 so Mali gets phone lane first; lanes: T163 pcdisplay, T171 phone, T172 PC, T170 tablet, T164 after T163; OPEN: PanVK fork license; no new patches/
2026-11-28 review65: T097 ok (phoc zink on Arc PASS, PNG y-flipped -> T164), T156/T159/T161 ok (accept logs), T160 blocked = my accept used bc (absent) -> awk, rerun PASS -> done; +T164 y-flip (pcdisplay) +T165 tablet wlroots aarch64 (tablet) +T166 phone IME E2E (phone); R62; no new patches/
2026-11-28 review64: T142 ok (accept log: all required cases red BATCH+NOBATCH), T157 ok (static aarch64+x86_64 ELF), T158 ok (8+6 JVM); T097 a25 running (pcdisplay), T156 waits on pcdisplay; +T159 ime APK staging (gradle) +T160 lodos-ime dry-run sock E2E (pure PC) +T161 tablet GLES bench (tablet); no new patches/
2026-11-28 review63: T151 ok (tablet guest zink on Turnip, textured red), T154 ok, T155 ok (guest side still tests LODOS_OSK=1 -> T156); T142 blocked by my accept bug (bgra_linear blue; spec-correct red) -> accept fixed, todo max14; +T156 guest keyboard env (pcdisplay) +T157 static lodos-ime (pure PC) +T158 kbd layout setting (gradle); no new patches/
2026-11-28 review62: T149/T152/T153 ok (accept logs verified); T150 closed done by reviewer: ICD UpdateDescriptorSetWithTemplate param-order bug fixed -> bridge textures red (R55 closed); T142 -> doc/regress only; T097 max28 retry; +T154 lodos-ime keys (pure PC) +T155 keyboard mode setting (gradle); no new patches/
2026-11-28 review61: T147 ok (TR squeekboard PNG verified), T148 ok (18 JVM, pure editor); +T152 app IME transport (gradle) +T153 guest lodos-ime crate (pure PC); queue T149 doing, T150/T151/T152/T153 todo, T142 deps T150; no new patches/
2026-11-28 16:20 coord: NIM key now in 9router; codex via 9router OK with nvidia/moonshotai/kimi-k3.1-pro (smoke pass), groq gpt-oss-120b FAIL (empty output). run.sh ROUTER_MODELS fallback chain: gemini-4-hydrogen -> kimi-k3.1-pro (per-model 1h cooldown). xai/openrouter also connected (untested). Copilot not connected (advise against: OAuth proxy ToS risk). Reload queued after current task.
2026-11-28 16:10 coord: NVIDIA NIM: user put key in Jan AI (flatpak), NOT in 9router -> 9router NIM calls 401. 9router NIM catalog stale (kimi-k2.6 etc EOL 410). Live NIM coders: moonshotai/kimi-k3.1-pro, z-ai/glm-5.3-flash, minimaxai/minimax-m3.1-flash (public /v1/models). Next: user adds NIM key in 9router (Providers->NVIDIA NIM->Add Connection) + Add Model these ids; test /v1/responses (groq had empty output there).
2026-11-28 16:00 coord: Groq backup BLOCKED: 9router /v1/responses returns empty output for groq models; codex 0.170 rejects wire_api=chat (broke config -> removed). Plan: direct Groq provider in codex (responses API, key orch/local/groq.key by user). codex login status = Not logged in (user to codexdegis). Self-wakeup scheduled 16:47 (session-only cron).
2026-11-28 16:00 coord: ROUTER smoke VERIFIED: codex via 9router gemini/gemini-4-hydrogen fixed bug + test ok in 145s (needs </dev/null; runner has it).
2026-11-28 15:55 coord: user connected Groq in 9router: groq/openai/gpt-oss-120b OK via /v1/chat/completions, /v1/responses returned no text (unverified for codex). NEXT: make 9router combo (gemini-4-hydrogen -> groq gpt-oss-120b) and set ROUTER_MODEL to it; verify codex router smoke (bg test was running at session end). Kilo Code: advised skip (OAuth-proxy risk like Kiro).
2026-11-28 15:45 coord: ROUTER implementer: codex -c model_provider=ninerouter (~/.codex/config.toml, env NINEROUTER_API_KEY from orch/local/9router.key) model gemini/gemini-4-hydrogen (only working free one: gemini pro/argon 429, gc 403, oc needs wreq-js = browser-impersonation lib, NOT installed). Order: agy -> codex -> router (all tasks) -> local (simple) -> wait. Quota -> router_limited_until 1h. touch orch/ROUTER_OFF to disable.
2026-11-28 15:35 coord: local backend -> llama.cpp Vulkan (~/development/llama.cpp, headers: ~/development/vkinc + ~/development/spirv), model ~/models/qwen3-coder-30b.gguf, user unit llama-coder.service (-ngl 99 -ncmoe 36 -c 32768 fa q8 KV, :8089, alias qwen3-coder-lodos), started/stopped per local task by run.sh; codex provider [model_providers.llamacpp] wire_api=responses in ~/.codex/config.toml. Bench: pp 156 t/s, tg ~10-14 t/s (ollama 94/9.6); smoke bugfix 142s. 9Router: providers oc(OpenCode free), gemini, gc(Gemini CLI), mmf connected by user; API key REQUIRED (listens 0.0.0.0:20128) -> user to save a dedicated key to orch/local/9router.key (coord never sees it); then wire codex provider ninerouter env_key.
2026-11-28 15:15 coord: LOCAL implementer live: ollama qwen3-coder:30b -> qwen3-coder-lodos:latest (num_ctx 32768), A750 71/29 CPU/GPU, gen ~9.6 tok/s, prompt ~94 tok/s; codex --oss smoke bugfix OK in 2m38s. run.sh: local branch (non-GPU/non-device, never last attempt, claims pcdisplay; touch orch/LOCAL_OFF to disable). Codex quota out 15:10 (new acct 92%->100% in ~3.5h). 9Router installed by user (localhost:20128, OpenAI-compat): Kiro REJECTED (dashboard risk notice: unlicensed sub proxy, ban risk); OpenRouter free API key pending (user pastes key; never in chat). Next: wire codex -> 9router provider as implementer after local proves out. Runner restarted 15:12.
2026-11-28 review60: T110 ok (PASS swipe diff 54, phosh unlocked on phone launcher path); T147 blocked a5 -> todo carbon max9 REVIEW60 (lodos-osk unit + dconf, no 2nd proot); T148 a2 test fails diagnosed -> REVIEW60 max6; +T151 tablet zink GLES on Turnip (tablet lane); R59; no new patches/
2026-11-28 review59: T110 blocked a12 = my accept swipe coords (y=2300 outside phosh edge zone) -> fixed via wm size, todo max14; T142 blocked a9: VKB_ICD_TRACE added but accept/script never enabled it; zink uses push descriptors -> +T150 push-descriptor trace ICD vs server (Arc accept), T142 deps T150 max12; T147 a1 running; no new patches/; R58
2026-11-28 review58: T144 ok (tablet guest glibc Turnip compute), T146 ok-ish (trace lacks SRCSUM but histogram shows 0 vkUpdateDescriptorSets vs 10 allocated/7 bound sets -> real lead); T142 blocked a6 (codex refused speculative fix) -> todo max9 REVIEW58 = descriptor-write path in ICD + unit test; T110 a10 running (phosh lock); stale T110 OPEN Qs removed; +T149 CI base (pure PC lane, T110 holds phone+gradle+pcdisplay)
2026-11-28 14:30 coord: T110 misdiagnosed 9x — lock in PNG is PHOSH lockscreen (English "Slide up to unlock"), Android unlocked. T110 -> todo max12 w/ note: phosh --unlocked + gsettings lock-enabled false/idle-delay 0; then swipe opens app grid. R56: implementer/reviewer must distinguish guest UI from Android UI (HyperOS=Turkish).
2026-11-28 review57: T143 ok (aarch64 glibc Turnip w/ kgsl, vk_icd exported), T145 ok (5 JVM); T110 blocked 9/9 lockscreen overlay -> status user; T142 a1-a2 impossible (implementer sandbox no /dev/dri) -> +T146 VKB_TRACE instrumentation run by accept on Arc, T142 deps T146; keyboard plan started: +T147 squeekboard PC (pcdisplay) +T148 IME bridge app side (gradle); D29 R57; no new patches/
2026-11-28 review56: T139 ok (bridge: texture data zero, draws ok -> R55), T140 ok (16KB 14 libs), T141 ok (tablet Turnip compute); T134 closed negative (D27); T097 blocked a24 -> todo max26 deps +T142 bridge upload fix (carbon); +T143 glibc Turnip KGSL (PC) T144 tablet guest compute T145 GuestGpuEnv (gradle); D28 R55 R56; no new patches/ (upstream n/a)
2026-11-28 13:40 coord: phone replugged, user keeps passcode (auto-lock 10min) and is present to unlock; T110 status user->todo max 9
2026-11-28 review55: T136 ok (native zink all upload paths red), T137 ok (Turnip Adreno 740 device on tablet), T138 ok (6 JVM); T097 blocked a20 -> key gap: phoc zink runs via vk-bridge, T136 didn't -> +T139 guest-bridge probe, T097 deps T139 max24; T134 residuals legit (D27); mesa-turnip README what/why fixed (check-patches ok); +T140 16KB align (gradle) +T141 tablet Turnip compute; R54
2026-11-28 review54: T130 ok (fps 30.00), T131 ok (turnip arm64 bionic, vk_icd exported; mesa-turnip patch README ok -> UPSTREAM candidate), T132 T133 T135 ok (JVM); T097 a18 still black -> todo max20 deps +T136 zink texture probe; T134 a2 running; +T137 tablet Turnip probe (tablet) +T138 CompositorIni (gradle); R53
2026-11-28 13:25 coord: Android 16 tablet shows "16 KB uyumlu değil" dialog for debuggable org.lodos.app (all jniLibs incl. libvulkan_freedreno, libtermux LOAD not aligned) -> covered BlackActivity; dismissed w/ "Bir Daha Gösterme". Reviewer: add task 16KB ELF alignment (-Wl,-z,max-page-size=16384 for all native/ + prebuilt .so, zipalign -P 16; accept: readelf LOAD align 0x4000 for every lib in APK) — needed for Play + 16K devices
2026-11-28 13:30 coord: tablet tuned (user OK): deviceidle whitelist +org.lodos.app, appops RUN_ANY_IN_BACKGROUND allow, standby bucket active; phantom procs monitor already off (max_phantom huge); screen timeout 10min kept (keeper BlackActivity keeps screen on during work, no lock -> wake is enough); no stay_on (would drain when idle)
2026-11-28 13:22 coord: tablet screen lock removed by user (UI accepts OK); org.lodos.app debug APK installed on tablet so keeper BlackActivity (AMOLED black) works; Samsung user 150 (Secure Folder) SecurityException on install is harmless
2026-11-28 13:25 coord: TABLET online: SM-X910 Tab S9 Ultra, SM8550/Adreno 740, Android 16 (sdk36), 4K pages, 11GB RAM, 1848x2960, /dev/kgsl-3d0 crw-rw-rw- (Turnip OK), screen lock ON (needs None for UI accepts), drains slowly on PC USB. run.sh: TABLET_SERIAL (orch/local/env + systemd.env), resource "tablet" (task field needs_tablet: yes or accept uses $TABLET_SERIAL -> use adb -s $TABLET_SERIAL), skip if tablet absent. watch.sh: tablet keeper (dim) + batt<=10% -> adb reboot -p tablet only. Reviewer: tablet tasks may now be queued (T131 turnip build -> tablet vkcube/zink via Turnip).
2026-11-28 review53: T128 ok (textured draw black, upload/raster ok -> T097 a17 tex filter, a18 last), T129 ok; T130 reopened (fps 19 vs cap30, accept tightened); T110 6/6 passcode overlay -> user; +T131 turnip build (PC) T132 DeviceClass (gradle) T133 profile fps cap (gradle) T134 GDPA<=20 (PC) T135 turnip in APK; R51 R52
2026-11-28 13:15 coord: phone push via Termux verified (user got notification); termux sshd :8022 + key lodos_termux OK
2026-11-28 13:10 coord: codex quota -> phone push (orch/phone/push.sh: termux-notification via tailscale ssh :8022, adb fallback) + hold_shutdown_until 3h (SWITCH_WAIT) in maybe_shutdown; orch/codex-switch.sh (device-auth) for Termux alias codexdegis; runner reload queued after next task end
2026-11-28 review52: T123 ok (flow 19/19), T126 ok (7 JVM), T127 ok (adaptive spin, sparse cpu 7x less); T125 -> done by reviewer (data in a3 log; my accept >=6 frames bug, phoc idle): upload nonzero + draw issued yet readback 0 -> +T128 upload/sample/raster probes, T097 deps T128; T110 fails = keyguard -> accept PHONE_LOCKED precheck, max6; +T129 FpsAutoController (gradle) +T130 fg fps cap (PC); R49 R50
2026-11-28 12:48 coord: phone screen_off_timeout 60000->1800000 (user OK) for T110 keyguard; RESTORE to 60000 after phone tasks
2026-11-28 review51: T122 ok (fg_flow move 16,0, gray 0), T124 ok (7 JVM); T097 blocked a16 (probe flag never enabled by accept, a14 claim false) -> +T125 probe run, T097 deps T125 max18; +T126 thermal fps governor (gradle) +T127 ring adaptive spin (PC); T123 running; R48
2026-11-28 review50: T118 ok (gdpa 249->56, zink+syncfd PASS), T119 ok (mapsync ok -> R46 closed), T120 ok (GLES readback works; T097 zeros = scene render), T121 ok (6 JVM); T116 blocked 5x -> split T122 fg_flow module (PC) + T123 layer wiring; +T124 game profile editor (gradle); T097 a14 running w/ REVIEW50 hint
2026-11-28 review49: T117 ok (4 JVM, real URL); T097 blocked a13 but diag useful: wlroots readback all zeros on zink -> todo max16 deps T119 (bridge mapped-mem sync test, suspect) + T120 (pixman control + testclear probe); T116 a5/5 + T118 running; +T121 FG profile knobs (gradle); R46 R47
2026-11-28 review48: T114,T115 ok; T112 -> done (a6 real fix; reverted a7 harness regression, fixed my accept scale bug, PASS on Arc); T097 a9 SEGV fixed but black, a11 wrong (0x80=GAMMA_LUT) -> REVIEW max13; T089 accept "readback" no longer claims phone lane; +T116 FG flow in layer (PC) T117 issue URL (gradle) T118 GDPA misses (PC); R45
2026-11-28 review47: T111 ok (bt -> icd desc-template NULL), T113 ok (4 JVM); T112 blocked: R frames dump black w/ move scene (M fine) -> carbon, layer.c dump path allowed, max7; T097 a10 awaiting Arc accept; T110 keyguard -> OPEN; +T114 bug-report redact (gradle) +T115 desc-template ASan test (PC)
2026-11-28 11:36 coord: user switched codex account (old one limited to 12-01); runner running T110+T112 on codex; phone away ~1h; NO_SHUTDOWN kept
2026-11-28 review46: T099 ok (blend M=36 midpoint), T108 ok (5 JVM), T109 ok (fsr 0.29ms/insert 0.05ms Arc); T097 a8 zink renderer on Arc but phoc SIGSEGV -> T111 backtrace diag, T097 dep T111 max11; +T112 FG moving scene (PC) T113 daemon logs (gradle); all free quotas hit 03:33 -> poweroff, restarted 11:28; R44
2026-11-28 11:30 coord: codex 30d quota 100% (reset 12-28), agy OFF, grok OFF -> no implementer; T110 a1 reached phosh lockscreen via launcher (docs/screens/T110-launcher-phosh.png) but accept not run; T097 blocked a8; orch/NO_SHUTDOWN set during interactive session
2026-11-28 review45: T103 ok (FIRST in-app phosh on phone as app uid, debug harness), T106 ok (M==R9), T107 ok; T099 blocked a8 M=16 (cur reads 0) -> REVIEW45, max11; T097 a7 running; +T108 manifest crash (gradle) T109 FG GPU stats (PC) T110 launcher->phosh (phone); R43
2026-11-28 review44: T104 ok (luma/pyr maxdiff 0), T105 ok; T097 a6 = glib log filter -> G_MESSAGES_DEBUG=all in pc-phoc-gles.sh, todo max8; T099 split -> T106 prev capture (FRAMEGEN=4, new accept) + T099 blend-only recipe; fsr1_core.c clang-formatted (builds); +T107 patch-doc linter; R42
2026-11-28 review43: T101,T102 ok (accept PASS, M-before-R checked in layer.c); T097 a5 + T099 a1 running; +T103 phone in-app phosh E2E (never run as app uid), T104 GPU luma/pyramid, T105 lodos-fg install/README (desktop-usable); upstream rows ok
2026-11-28 review42: T094,T096,T098 ok; T100 blocked by my accept SIGPIPE -> fixed, PASS, done; T097 stale wlroots lib -> accept rebuilds, todo max6; T099 a2 relabel cheat reverted, layer.c clang-formatted (T078+T098 PASS), split T101 (insert-before copy) + T099 (blend, FRAMEGEN=3); +T102 lite manifest select (gradle); D26 R39-41
2026-11-28 review41: T092 ok (4 JVM, redaction); T098 blocked 5x (codex ~40s/attempt, never edits dense one-liner layer.c) -> todo max4 w/ explicit fg_insert_dup recipe, D-after-R; T099 REVIEW (M before R); +T100 lite rootfs (pure PC); T094 phone running; R38
2026-11-28 review40: T088,T090,T095 ok; T093 blocked 7x (no 2nd-present code) -> T098 copy-insert + T099 blend; T091 failing on missing wlr_* syms (lib built backends=[], xwayland off; stub whack-a-mole) -> T096 guest full-ABI rebuild + T097 rerun; R37
2026-11-28 review39: T087 ok (AAudio track+PCM bytes on phone); T093 PASS fake (synthetic M logs) -> reopened max7, accept pixel-checks midpoint+downstream presents; T090 falsely held phone lane ('readback'~adb) -> fixed; +T094 phone input E2E, T095 bvw README (upstream rule); R36
2026-11-28 review38: T086 ok (GPU mid psnr>=99, 0.14ms Arc); T089 blocked 5x (codex no /dev/dri, wrote only blocker doc) -> split T090 patch+build / T091 runtime; +T092 bugreport logs (gradle) T093 FG present insertion (PC); T087 phone audio running; R35
2026-11-28 review37: T056,T057,T083,T084,T085 ok (accept PASS); T073 accepted as negative verdict (phoc pixman, no DRM fd) -> T089 wlroots no-DRM patch; +T086 GPU midpoint (PC) T087 phone audio T088 LaunchRouter (gradle); R33 R34
2026-11-28 review36: T078 ok (FSR at present, energy>blit), T081 ok (flow ref 4 cases), T082 ok (8 JVM); T056 blocked=accept pgrep self-match -> fixed, todo max8; T073 a2 zink renderer ok but PNG black -> REVIEW; T057 running on phone; +T083 midpoint (PC) T084 GameLaunch (gradle) T085 GPU flow (PC); R32
2026-11-28 review35: T079 ok (6 JVM), T080 ok (design doc, 5-step split); T071 blocked=accept stderr not tee'd -> fixed, rerun PASS, PNG verified -> done; phone off adb (T056/T057 stall); +T081 flow ref (pure PC) T082 game profiles (gradle); R31
2026-11-28 review34: T069 ok (752x423 PASS), T076 ok (8 JVM), T077 ok (reproducible sha); T071 blocked 4x (codex stops at "FSR missing") -> scope cut to PNG dump, max7; +T078 FSR at present, T079 rootfs space (gradle), T080 FG design (research); D25
2026-11-28 review33: T074,T075 ok (accept PASS); T069 blocked=design (undefined currentExtent) -> D24, accept +LODOS_FG_OUTPUT, todo max9; T056 blocked only "no phone" -> todo max6, json renamed; T073 accept running; +T076 presets loader (gradle) T077 rootfs packer (pure PC)
2026-11-28 review32: T028 ok (FIRST PHONE GUEST APP via DisplayActivity, 120f PNG), T072 ok (8 JVM), T055 ok as negative verdict (D23); T069 blocked -> reviewer -Bsymbolic fix, todo max6 REVIEW caps debug; +T074 start desktop (gradle) T075 compat presets (pure PC); codex quota -> grok implementing
2026-11-27 review31: T065,T070 ok (PNG red xterm; 6 JVM); T067 blocked=harness swiftshader fallback -> fixed, rerun PASS on Arc (gears PNG) -> done; T069 stub crashed (device_select recursion) -> split T069 skeleton + T071 FSR present; T055 accept pgrep fix + REVIEW, max5; +T072 onboarding (gradle) T073 GPU phosh (pcdisplay); D22
2026-11-27 review30: T063 (gdpa 249), T066, T068 ok (accept PASS); T065 blocked 5x (lazy Xwayland, so argv scan finds nothing) -> reset carbon max4 with new approach; +T069 fg layer (pure PC), T070 settings (gradle); T067 mesa patch already in UPSTREAM.md; R29 closed
2026-11-27 review29: T064 ok (accept PASS); T065 blocked=guest lacks python3 -> todo max5 REVIEW host-side scan; T063 a2 running; +T066 input (gradle) T067 kopper no-render (pcdisplay) T068 lodos-fg FSR1 (pure PC); D20 D21
2026-11-27 review28: T027,T060,T061,T062 ok (accept PASS); T028 a2 fail = phone off adb (todo); phone tasks T028/T055-57 stalled -> +T063 pure PC, T064 gradle, T065 pcdisplay (3 lanes)
2026-11-27 review27: T053,T054,T059 ok (accept PASS); T058 blocked=accept greedy-regex bug -> fixed, reran PASS -> done; T028 a1 fail -> REVIEW hints max5; T027 a5 running; +T060 (gradle) T061 T062 (pure PC) for lanes; R27
2026-11-27 review26: T052 ok (accept PASS, 6 JVM tests); T027 blocked=guest compile err (fixed _POSIX_C_SOURCE) -> todo max6 scope narrowed; T025 parked (user); +T058 cmd batching, T059 audio relay (pure-PC lanes); R26
2026-11-27 review25: T026 ok (accept PASS: native extract 1952ms vs 199s); T025 blocked a3 (shim untested on device) -> todo carbon max5 w/ REVIEW debug hints; queue 8 todo, phone on adb
2026-11-27 review24: T043 ok (FIRST PHONE DESKTOP: phosh lockscreen PNG on POCO), T051 ok (zink eglgears via ICD WSI PNG); T025-T028 hold->todo; R25
2026-11-27 review23: T049,T050 ok (accept PASS; 440Hz wav; calc PNG verified); phone off adb; +T053 lite wiring, T054 audio in APK (PC-only); R24
2026-11-27 review22: T047,T048 ok (accept PASS; vkcube PNG via ICD WSI verified; 17 JVM tests); phone off adb; +T051 zink-on-wayland, T052 session UI (PC-only); R23
2026-11-27 review21: T045,T046 ok (accept PASS; PNG lockscreen via lodos-init PID1; 14 JVM tests); phone off adb; +T048 session FGS, T049 audio, T050 app smoke (PC-only); D19
2026-11-27 review20: T042,T044 ok (accept PASS; PNGs grid+foot verified; 9 JVM tests); phone off adb; +T046 GuestLaunch, T047 ICD WSI (PC-only); D18
2026-11-27 review19: T040,T041 ok (accept PASS: 7 JVM tests; syncfd SYNC_FD+OPAQUE on Arc); phone off adb; +T044 lite mode core, T045 lodos-init PID1 PC phosh (PC-only)
2026-11-27 review18: T038,T039 ok (accept PASS; PNG verified phosh lockscreen = first desktop); +T042 unlock/grid via inject, T043 phosh on phone
2026-11-27 review17: T036,T037 ok (claude-impl during agy quota; accept PASS, PNG verified: foot in nested phoc); next T038 phosh first desktop; queue T038-T041 PC-only
2026-11-27 review16: T034,T035 ok (accept PASS: 4 wl tests+PPM; zink triangle via ICD); phone off adb; only T036 runnable PC -> +T039 init musl, T040 bugreport, T041 syncfd
2026-11-27 review15: T024,T033 ok (accept PASS: box64 hello/bash/bench; 9 cargo tests); T025 a1 phone drop (todo); phone away -> +T036-T038 PC desktop path (directive)
2026-11-27 review14: T031,T032 ok (accept PASS: 14 cargo tests; Intel triangle via ICD 110 calls); phone back on adb -> T024-T028 runnable; +T035 zink over ICD
2026-11-27 review13: T029,T030 ok (accept PASS: Intel compute via ICD, 11 JVM tests); phone still off adb; +T032 host triangle, T033 rootfs extractor, T034 wl headless (PC-only)
2026-11-27 review12: T024 a1 fail (phone disconnected, not quality) -> REVIEW hint, max4; all phone tasks stalled -> +T029 vk host compute, T030 wizard, T031 lodos-init (PC-only)
2026-11-27 review11: T022,T023 ok (carbon, accept PASS: green pixels, guest vulkaninfo Mali); untracked __pycache__; +T027 vk work, T028 guest display
2026-11-27 review10: T020,T021 ok (agy neon, accept PASS); +T024 box64, T025 elogind sessions, T026 fast extract
2026-11-27 review9: T018,T019 ok (accept PASS, Mali via proot glibc client); +T023 guest ICD
2026-11-27 review8: T016,T017 ok (accept PASS); +T020 app-uid rootfs, T021 elogind init, T022 first pixels
2026-11-27 review7: T014,T015 ok (accept PASS on phone); +T018 vk e2e, T019 glibc client; R14
2026-11-27 review6: T012 unblocked (locale bug, fixed run.sh:105 LC_ALL=C) -> done; T013 ok; +T017 app-uid probe
2026-11-26 review5: T010,T011 ok (claude-impl, accept PASS); +T014 vk-layer cleanup, T015 transport, T016 phosh probe
2026-11-26 review4: T008,T009 ok (claude-impl); +T012 vk codegen, T013 wayland srv
2026-11-26 review3: T006,T007 ok (claude-implemented, agy quota); +T011 guest apt
2026-11-26 review2: T002-T005 ok; +T008 rust, T009 ahb probe, T010 vk-layer BC1; D13
2026-11-26 review1: T001 ok; T002->user (HyperOS adb install); +T005-T007 (rootfs/proot via adb shell)
2026-11-26 T000 orchestration built, service enabled, T001-T004 queued
2026-11-26 seeded ai.md; plan agreed
- 2026-11-28 16:42 coord: run.sh haiku implementer (codex->haiku->router->local), cap 5h<0.50 7d<0.85 via rate_limit_event; HAIKU_OFF to disable. 7d util was 0.64.
- 2026-11-28 16:50 coord: 9router had died (terminal closed) -> user unit 9router.service (127.0.0.1, Restart=always). gemini-4-hydrogen 429 daily quota; NIM kimi-k3.1-pro hangs (no reply 90s), other NIM coders EOL 410. codex ninerouter: retries 2, idle timeout 180s (was stuck 1h).
- 2026-11-28 16:58 coord: groq key saved+API ok, but codex->groq /responses = 'invalid JSON body' (codex request fields unsupported). groq removed from ROUTER_MODELS (provider code kept; add 'groq:openai/gpt-oss-120b' when fixed, e.g. via responses->chat shim).
- 2026-11-28 17:12 coord: NIM direct (orch/local/nim.key) also hangs on all live coders (kimi-k3.1-pro, glm-5.3-flash, minimax-m3.1-flash; key ok, others 410 EOL) -> NIM free capacity, not 9router. NIM removed from ROUTER_MODELS. Groq via 9router+codex: qwen3-32b/llama-3.3 time out, gpt-oss-120b no tool calls; groq free TPD too small for agent tasks anyway. CODEX_OFF set (user: account done). Haiku = main implementer.
- 2026-11-28 17:59 coord: T160 done (accept had bc dep, review fixed, rerun PASS). T162 tablet glmark2 score 201 (zink/Turnip, null-glesv2 offscreen 1280x720).
- 2026-11-28 18:10 coord: USER DECISION alpha requires Mali GPU accel (vk-bridge) — reviewer: prioritize Mali/vk-bridge path over tablet extras; tablet = showcase only. T150 (vk-bridge push-descriptor diag) blocked -> replan first.
- 2026-11-28 18:15 coord: BIG: community PanVK-kbase forks run open Mesa Vulkan on Android mali_kbase rootless (zenithblue-oss/panvk-kbase-android ★187, G720 tested). New T171: glibc build in phone guest = Turnip-like path for Mali, may replace vk-bridge. License of fork unknown (no LICENSE) -> ask user before redistribution.
- 2026-11-28 18:18 coord: reuse scan -> docs/research/reuse-2026-11.md (PanVK-kbase-termux, wlroots-android-bridge zero-copy, tawc/tawcroot, GameNative box64/FEX stack). T171 hint added; T172 research zero-copy display/tawcroot.
- 2026-11-28 18:28 coord: tablet screen-on glmark2 230 (was 201); Adreno cur_freq stuck 220MHz (min) during run -> devfreq not ramping is the main cap; T170 updated (sustained perf mode / perf hint / remove per-frame sync).
2026-11-28 T170 a1 (haiku runner): scripts/tablet-glmark2-diag.sh written; 6 variants running (baseline, frame-end none/finish, off-screen=8, glthread, glthread+none) -> docs/research/turnip-tablet.md `## perf diag (T170)`
- 2026-11-28 19:00 coord: Gemini CLI personal OAuth discontinued by Google ('no longer supported for Code Assist for individuals, migrate to Antigravity') -> AI Pro coding quota only via agy (Antigravity). GEMINI_OFF set.
- 2026-11-28 19:01 coord: agy 'Individual quota reached, resets in 148h' -> ~Cum 04 Ara 23:37 (agy_limited_until set; AGY_OFF can be removed then). NOTE: agy rejects model 'gemini-4-neon-high' now -> runner agy branch must map/omit --model before re-enabling.
- 2026-11-28 20:42 coord: OpenCode free models implementer added after haiku (opencode run -m opencode/deepseek-v4.1-flash-free; smoke file write 3s OK; glm-5.3-flash-free failed). OC_OFF to disable.
- 2026-11-28 20:50 coord: agy Claude models have separate quota (agy models: claude-sonnet-4-6, claude-opus-4-6-thinking, gpt-oss-120b-medium OK; gemini quota reached). Runner: escalation tier att>=3 -> agy Sonnet 4.6, last attempt -> agy Opus 4.6 (6h cooldown on quota). AGYC_OFF disables.
- 2026-11-28 22:23 coord: user: local model removed (qwen3-coder-30b gguf + ollama tags deleted, LOCAL_OFF). llama-coder.service kept but unused.
- 2026-11-28 22:57 coord: MILESTONE T171 a1: PanVK-kbase glibc in phone guest opens /dev/mali0 rootless, vulkaninfo PanVK-G720 MC7, zink renderer on PanVK, glesprobe all cases OK, BENCH fps 985-1228 (tablet Turnip 1077). Only accept grep failed (fixed: panvk|g7x0).
- 2026-11-28 23:05 coord: opencode free bench: deepseek-v4.1-flash L1-L7 all PASS (3-80s); hard L8-10 invalid (quota). beam/flint/nemotron-3.5-super L1-4 pass; mimo L1-2; nemotron-3-ultra none. 'Free usage limit reached' is SHARED across opencode free models, hit after ~40 runs/1h (parallel bench). A bench agent deleted files outside its dir (scratchpad setup) -> runner opencode now in bwrap (FS ro except repo/tmp/caches). Free models cooled down 4h.
- 2026-11-28 23:16 coord: OpenRouter key saved (orch/local/openrouter.key): free tier limit 50 req/day, only ~10 :free models (nemotron 3.5 super/ultra, flint, gemma-4, ernie...). opencode catalog lacks them (Model unavailable) -> not integrated (~1 agent task/day, low value). With one-time 10 USD credit limit becomes ~1000/day.
- 2026-11-28 23:18 coord: T171 DONE (Mali PanVK milestone). agy Claude quota exhausted after ~3 runs, resets in 165h (~05 Ara 20:18); cooldown files set. Now only router gemini works until opencode free resets (~4h) and Haiku Tue 15:00.
- 2026-11-28 23:26 router: +gemini-4-argon,3.8-flash,3.7-flash (per-model free quota); all 429/hang now
- 2026-11-28 23:29 9router: 8 gemini-cli oauth accts all 403 (projectId empty; Google cut Code Assist individuals for 3rd-party CLIs). Fix = per-account AI Studio API keys as gemini apikey conns
- 2026-11-29 00:22 haiku: user -> 7d cap 0.90, pacing off (HAIKU_PACE=1 to re-enable); coordinator reserve 10%
- 2026-11-29 00:32 user: HAIKU_OFF (pause)
- 2026-11-29 01:02 9router: +gemini key 'ademinkey' (work acct, pri1) works; lodos key 429
- 2026-11-29 01:02 router: cheap-first (3.8/3.7-flash), att>=3 -> hydrogen/argon first (ROUTER_HARD)
- 2026-11-29 01:03 router: hydrogen first again (free tier: same $0, flash free ~20 RPD)
- 2026-11-29 01:06 workpack: T210(+T206) via friend's Antigravity (AI Pro), bundle+WORK.md -> patch back
- 2026-11-29 01:18 workpack1: T210 PASS, T206 PASS after accept fix (dxvk 2.7.1 req exts=4, verified src). local T206 lane still running a4 - recheck
- 2026-11-29 01:20 workpack2 sent: T211 arch doc, T212 license audit, T213 selftest+CI (status user)
- 2026-11-29 01:33 workpack2: T211,T212 PASS; T213 2 fails (license-audit FP on gitignored third_party/src GPL texts -> T214; ci-native PLT reloc -> T215 runner). workpack3 sent: T214,T216,T217,T218
- 2026-11-29 01:44 workpack3: T214(accept fix),T216,T217,T218 PASS; T213 waits T215. workpack4 sent: T219,T220,T222
- 2026-11-29 02:08 workpack5 ready: T223,T224,T225
- 2026-11-29 02:12 workpack4 (agy neon): T219,T220,T222 PASS; T219 claims spot-checked vs mesa main panvk_vX_physical_device.c (exact lines match). PanVK G720: DXVK missing 6 core feats (fillModeNonSolid,multiViewport,clip/cull dist,GS drirc), vkd3d missing 2 (xfb,robustImageAccess2). T220 decision: host-alloc AHB + guest dmabuf import, 3 slots, sync_fd; T220-1..7 breakdown
- 2026-11-29 02:16 workpack6 ready: T226 (rust ahb_proto), T227 (panvk feats plan), T228 (C proto)
- 2026-11-29 02:30 workpack6 (hydrogen): T226 9 tests, T228 7 tests, T227 PASS; rust: 0 unwrap outside tests, 19/19 unsafe w/ SAFETY. workpack7: T229,T223,T224,T225 (pack5 was skipped)
- 2026-11-29 02:40 workpack7: T229(11 rust tests),T223,T224,T225 PASS. workpack8 (12 tasks T230-T241) sent
- 2026-11-29 03:10 ROUTER_OFF (both gemini keys 429 till ~10:00; remove then). oc free models back 03:04. T206 keeps being re-queued by quota path after done (race) - recheck
- 2026-11-29 03:10 workpack8: 12/12 PASS (accept fixes: T232 awk, T241 headless+serial; flaky ahb_pool fd test -> T242 runner). Work-PC agy total ~30 tasks tonight, +13.5k lines (docs, license/SPDX, CI, site, zero-copy proto/pool/server/client + e2e). alpha est ~78%
- 2026-11-29 03:29 claudex (sasdsamatt123/claudex, MIT, vetted: only provider endpoints, keys 0600 in ~/.claudex/profiles). zai glm-4.7-flash works (slow ~80s/simple tool turn) -> runner branch after opencode, 1 lane. minimax: model access error (no plan?), openrouter qwen3-coder:free gone -> unused
- 2026-11-29 03:31 +orfree lane: openrouter/free works (tool call ok, fast); limit ~50 req/day free -> ~1 task/day
- 2026-11-29 03:52 coord: reload fixed (zai T166, orfree T196 running). PC kapanıyor; 10:00 açılışta: rm orch/ROUTER_OFF (timer reboot'ta kaybolur), runner+lanes kontrol.
- 2026-11-29 11:40 review: T209+T242 done/ok (code swept into T209 commit, R67). no adb devices -> phone/tablet tasks idle; +T243(gradle) T244(pcdisplay) T245(pure PC) AHB-WSI chain. rm ROUTER_OFF (past 10:00).
- 2026-11-29 11:45 coord: T209/T215/T242 done (deepseek a1); T213 accept PASS (selftest 19/0) -> done; ROUTER_OFF removed; deepseek limited again 4h; zai T166 a2, orfree T243.
- 2026-11-29 12:00 coord: phone app crash fixed (registerReceiver RECEIVER_EXPORTED on API33+, from T166 wip); APK rebuilt+installed; Phosh app grid OK on phone. Build env: ANDROID_HOME=~/development/android (android/local.properties missing).
- 2026-11-29 12:10 coord: +T246 phone phosh home look (favorites, dark, device TZ/locale) per user (expected GNOME-like portrait desktop; full gnome-shell blocked by R4).
- 2026-11-29 12:25 coord: T246 done by coord: phone phosh home GNOME-like (7 favorites, TR locale, local TZ, scale 3, Nautilus opens). Open: apps light theme (needs xdg-desktop-portal-gtk/gnome settings portal).
- 2026-11-29 12:30 coord: apps dark via ADW_DEBUG_COLOR_SCHEME; +T247 spike full GNOME Shell (mutter headless+screencast vs nested) per user goal.
- 2026-11-29 12:35 coord: T247 path found on PC: rootful Xwayland + gnome-shell --nested (mutter 48.7) renders overview+dash; +T248 phone port (runner). Claude weekly 89% -> user rule: implement <=90%, coord <=95%; coord stops implementing.
- 2026-11-29 12:45 coord: idle poweroff watchdog (orch/idle-poweroff.sh, user timer lodos-idle-poweroff every 10m): no implementer proc 3 checks -> notify+poweroff; skipped while orch/state/coord_busy (<6h) or orch/NO_IDLE_POWEROFF. Timer is transient (lost on reboot).
- 2026-11-29 12:50 review: T243/T245 blocked = infra (9router 401 auth, no code written) -> reset todo a0; run.sh router auth err -> quota path (no attempt burn); ROUTER_OFF; queue T243(gradle)/T244(pcdisplay)/T245(PC) runnable; T248 coord-owned (status user).
- 2026-11-29 13:10 coord: T248 haiku: gnome-shell on phone alive but sized wrong (800x600 corner) -> T248 back to runner todo with notes; phone reverted to phosh mode; coord_busy removed (idle poweroff armed). Claude weekly 90% -> coord stops implementing.
- 2026-11-29 14:10 coord: 9router now 429 quota (both gemini keys) -> ROUTER_OFF correct; timer lodos-router-on2 removes it 11-30 10:05 (lost if PC off).
- 2026-11-29 14:15 coord: touch offset fixed (TouchMapper output was hardcoded 1080x2400 while phoc mode now real size); fixed T166 wip build break (private imeOn in GuestSessionService). R68: runner add -A commits broken wip into master.
- 2026-11-29 21:20 review81: T244 blocked a4 (zai) = own test bug (run_listener w/o env -> None; UnixStream vs SEQPACKET) + ahb-e2e lodos-wl mode missing -> todo max 6 + REVIEW; T245 a1 running (zai); queue T244(pcdisplay)/T245(PC)/T248(phone)/T192(tablet); all free quotas out except zai; no new patches/.
- 2026-11-29 22:10 review82: T245 a4 blocked -> coord 1-line fix (_GNU_SOURCE guard), remaining test bug (ok case no LODOS_AHB_WSI_SOCK) -> todo max6 REVIEW; T244 a6 blocked (zai applied 0 hints; also found serve() on listen fd w/o accept) -> rescoped single-file recipe a0, e2e step split to T249; T166 a4 running (zai). Queue: T166 phone(doing), T244/T245 PC, T249 dep, T202/T248 phone, T192/T196 tablet. No new patches/.
- 2026-11-29 22:05 coord: user: 2.6GB too big. Phone: rootfs 2.0G + rootfs2 550M (old probe), locale 287M, doc 62M, APK 11.5M. -> T250 (runner) shrink to <=1.7G; Lite profile later. Alpha ETA told user ~1-2 weeks (free quotas).
- 2026-11-29 22:09 coord: user: no back/exit/recents, stuck in app. Cause: no back handler + no gesture exclusion (Android eats bottom swipe). -> T251 (runner).
- 2026-11-29 23:40 review83: T202 blocked (zai script ran guest cmds on PC host) -> REVIEW rewrite recipe, stays blocked for strong impl; T166 blocked (zai gateway err) same; run.sh: lanes wait 600s instead of shutdown-check while another lane runs (fixes 44 runner commit spam; active on restart); queue T244 doing, T245 PC, T248/T250/T251 phone; no new patches/.
- 2026-11-30 10:20 coord: DEMO prep (user override at 95%): phone OK (phosh home, Files opens, swipe-up overview works via adb). close-button gsettings tried, no effect, reverted. T248/T250/T251 status hold until 20:00 (timer lodos-demo-unhold) so runner won't touch phone during demo.
- 2026-11-30 10:27 coord: T251 core done+phone-verified (EdgeBand remap + back->overview). APK installed. Rest (top panel check, nav script) left to runner after 20:00 hold.
- 2026-11-30 10:44 coord: Console fixed (fake /proc/stat proot bind), squeekboard OSK on, fastfetch at terminal start (OS/RAM/disk, logo top), EdgeBand 56dp. Phone-verified (docs/screens/phone-console-fastfetch.png). T166 Android-IME bridge still blocked; squeekboard is the working keyboard now.
- 2026-11-30 10:51 coord: btop failed (/sys/devices/system/cpu denied). GuestLaunch now binds fakes for /proc/{stat,loadavg,uptime,version,vmstat} + /sys/devices/system/cpu when unreadable. LODOS_IME no longer forced in debug (bridge unfinished, squeekboard default). btop NOT verified (adb keyevents get swallowed by Gboard composing; T166 issue: DisplayActivity still shows Android IME). User to test btop via squeekboard.
- 2026-11-30 10:53 coord: user: Files empty home, wants long-press/2-finger menu, scroll, new folder -> T254 (hold until 20:00).
- 2026-11-30 10:58 coord: Epiphany fixed: bwrap sandbox fails under proot (/proc/sys/kernel/overflowuid) -> WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1 + WEBKIT_DISABLE_DMABUF_RENDERER=1 in start scripts. Opens with OSK (docs/screens/phone-epiphany.png); page load not verified.
- 2026-11-30 11:12 coord: btop works (fake /sys/devices listing + real children re-bound); needs 80 cols (portrait 43) -> landscape/zoom. OSK hide/show -> T251 update 2.
- 2026-11-30 11:28 coord: user: OpenRouter lane off (orf_limited_until +1y; delete file to re-enable). Idle-poweroff timer re-armed (transient lost on reboot): PC powers off after ~30min with no implementer.
- 2026-11-30 12:02 coord: user black screen on LodOS open = phone keeper's BlackActivity (dim overlay) sat on top of LodOS task; keeper restore force-stopped LodOS. Fix: BlackActivity own taskAffinity, keeper restore taps instead of force-stop. lodos-phone.service stopped for demo today (enabled, restarts on boot; now harmless).
- 2026-12-01 18:14 coord: user asked: install ponytail (DietrichGebert/ponytail, MIT, 202k stars; hooks audited: local node only, no network; writes ~/.config/ponytail config). Installed Claude Code plugin ponytail@ponytail 5.3.3 (user scope) + OpenCode plugin @dietrichgebert/ponytail. Active from next session start (this coord session + running Haiku agent not affected).
- 2026-12-01 22:55 coord: T254 a5 reverted: switched to release APK (non-debuggable) broke run-as scripts; user lost app access. Reverted to debug APK with build/ keystore. T254 a4 already passed accept (HOME_DIRS=47 SDCARD_LINK=1 SCROLL=1 LONGPRESS_MENU=1 CRASH=0). T254 done.
