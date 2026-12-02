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

D36 proot overhead (T322): Track1 patch proot (Android ioctl arg filter from localdesktop GPL-3, then BPF bsearch/fstat audit); Track2 tawcroot (MIT) opt-in backend after arm64 bench+compat matrix; proot stays default
D35 game mode P0 = game presents directly to lodos-wl (kiosk, no phoc/phosh), lodos-game.target in guest, LAUNCH intent backend; gamescope/cage optional spikes (T314 docs/research/game-mode.md)
D34 wlroots AHB target (patch 0003) reuses ICD wsi_ahb_swap/ahb_wsi_client (no 2nd protocol client); allocator src lives in native/wlr-ahb, copied into wlroots tree by build scripts (T265)
D33 S4 Windows runtime = Hangover ARM64EC prebuilt (FEX libarm64ecfex) primary, box64+x86_64 wine fallback (T194); D7 order revised for wine path; reuse upstream debs, no own wine build
D32 shippable kbase candidate = JimVulkan/mali-panvk@58f2c55 (MIT, G720/CSF, no GPL UAPI headers; T182); build its full Mesa 27 tree directly instead of porting to our pin (T184); zenithblue stays local-only reference
D31 kbase src w/o LICENSE: build locally for private device tests only (third_party gitignored, never committed/in APK) until license cleared (review69); APK loads Mali driver from <filesDir>/gpu/panvk, not bundled (T183)
D30 Mali guest GPU = REUSE-FIRST glibc build of community PanVK-kbase (zenithblue-oss/panvk-kbase-android; open Mesa PanVK on Android mali_kbase /dev/mali0, rootless, G720 tested) loaded in guest like D28 Turnip; zink on top. vk-bridge (D13) becomes fallback for unsupported Mali gens. Alpha REQUIRES Mali accel (user 2026-11-28). T171 first.
D38 2026-12-02 PanVK guest builds must enable Mesa WSI platform (T340: empty -Dplatforms= -> zink kopper NULL CreateSurface segfault); T343 fixes, T339/T316 wait T345
D39 2026-12-02 T347 made PROOT_FAST_FSTAT=1 default for app sessions (apt/setup off) -> overrides D37 only once T355 drops getdents64 skip (T337 UNSAFE_GETDENTS)
D40 2026-12-02 D39 active: T355 landed (fast fstat default safe); WSI zero-copy blocker = Mesa WL WSI chose shm on PanVK-kbase -> T358 source diag before more T316 phone reruns
D37 2026-12-02 PROOT_FAST_FSTAT (0002): T337 no gain (GTK import 97->105ms) + leaks .l2s.* -> keep default off (T338 opt-in), no further work. Proot ioctl filter 0001 kept (T327 phone 130->0.36us/call).
D41 2026-12-02 T367: tawcroot -i 1000 = 10/11 PC apps, 25-50% faster than proot (nautilus 142 vs 172ms, settings 219 vs 397); proot stays default until Epiphany fixed (T368) + phone A/B (T365); app opt-in runner T370
D43 2026-12-02 proot 0003 BPF bsearch: equiv OK (451) but T374 no measurable gain -> kept applied, proot seccomp perf work closed.
D42 tawcroot Epiphany NO_WINDOW = known limitation (opt-in runner only); tawc 0004 CLONE_FS removed (ineffective). T368 parked.

## HARD LIMITS (unsolvable rootless)
real systemd; flatpak/snap/docker/podman (no userns); kernel anticheat; VA-API hw decode; raw sockets/<1024 ports/vpn/kmods; direct usb/bt; 16K-page devices problematic (future)

## RISKS
R81 HyperOS user_refresh_rate=60 caps panel at 60Hz despite app 120Hz request (T353); not fixable rootless, user setting.
R80 phone app driver dir is legacy unmarked (=user-owned) -> bundled PanVK never installed in app path (T357); phone tests must verify loaded lib SHA. (mitigation T383)
R79 APK signing key change = forced uninstall = app rootfs wiped on devices (2026-12-01 phone). Keep stock ~/.android/debug.keystore for all build types; implementers must never touch signingConfigs; installs never uninstall/pm clear.
R78 (mitigation T278 sandbox) proot = no PID/bus isolation: implementers running pkill/killall/systemctl in guest can hit HOST session (T276 killed desktop 2026-12-01) -> tasks touching init/systemd/dbus must forbid pattern kills and host /proc,/run/user binds
R1 mali: PRIMARY now PanVK-kbase (D30; risk: SELinux on /dev/mali0 from proot, kbase ABI per vendor kernel, fork license -> MIT JimVulkan D32; G720 arch12 coverage unverified) | fallback bridge glibc<->bionic (boundary proven T019; remaining: full API surface/pNext/memory) | R57 T146-style accepts that only check trace exists let implementers pass w/o needed data -> accepts must grep the specific fields | R2 mali lacks BCn etc -> transcode | R3 own wayland host (shm CPU path ok T022; zero-copy AHB/dmabuf pending) | R4 mutter can't nest in wayland -> headless+pipewire or patch | R5 fex under proot | R6 phantom process killer -> onboarding guide | R7 HyperOS blocks 1st adb install (guardprovider missing; manual 1st install worked) -> end users may hit MIUI restrictions | R8 app-uid: nativeLibDir exec + dma_heap ok (T017/T020) CLOSED | R10 proot rootfs+apt at app uid OK (T020) CLOSED; first-run extract 1.95s native (T026) CLOSED | R11 Mali DMA_BUF export broken (getMemoryFd fd=-1) -> export only via AHB; dma_heap ok at app uid | R12 vk-layer ICD handles (loader magic) -> bridge must use vk_icdGetInstanceProcAddr; libcutils non-NDK (T014) | R13 shell uid can't bind path AF_UNIX (SELinux); app uid OK (T017) -> abstract/unix2abstract only for adb spikes | R17 bridge mapped mem = memfd shadow + memcpy sync on flush/submit/wait (T029) -> perf cost for big buffers; later AHB-backed zero-copy | R14 ring spin vs futex: short spin -> 100x latency; need adaptive spin/per-thread tuning (power) | R15 proot cgroup2 ro -> elogind no sessions/polkit (T025) | R18 lodos-init guest musl static built (T039 CLOSED-ish; aarch64 run untested) | R19 phoc nests w/o new protocols (T037 CLOSED-ish); phoc ignores request_state resize -> mode pinned via phoc.ini | R16 phone adb drops on PC suspend/resume -> phone tasks stall | R20 zink over ICD: 354 GDPA misses (T041); no WSI in bridge -> T047 guest-side WSI (readback+wl_shm v0, AHB zero-copy later) | R22 phosh gestures in wlctl are fixed fractions @720x1600 phosh 0.46; keypad auto-hides (T042) | R21 rootless => no zram for lite mode; use smaller rootfs/mem limits | R23 ICD WSI v0: 2 CPU copies/frame + sync present + no OUT_OF_DATE/resize (T047) -> AHB zero-copy later | R25 mesa wayland EGL needs DRM render node in dmabuf feedback for kopper (T051); phone proot has no /dev/dri -> custom mesa/kopper patch (D10) | R24 audio guest relay = socat stopgap (T049); replace w/ tiny static relay | R26 parallel lanes: runner commits with add -A -> one lane's files land in another task's commit (T052 code in 'T027: blocked'); history attribution only, not data loss | R31 accept scripts must capture stderr (2>&1) when grepping layer/lib logs (T071 false-blocked 7 attempts) | R30 codex gives up on big multi-part tasks after 1-4min ("not complete") -> keep tasks single-deliverable | R27 lanes share build/ dirs: accept scripts touching same outputs (build/vk-bridge/host-triangle) race (T027 a4 vs T058); codex sandbox has no GPU -> GPU checks only valid in runner accept; codex then 'fixes' by adding SW fallbacks (T067) -> D22 | R28 rootfs manifest URL/sha placeholders (T060) -> need published rootfs artifact (own mirror, R9) before P1 release | R32 pgrep -f in adb shell self-matches its own sh -c cmdline -> use [x]bracket patterns (T056) | R33 wlroots nested backend needs DRM fd for gles2/vulkan -> phoc pixman only w/o render node (T073); fix = wlroots no-DRM patch (T089) | R34 accept PASS on side probe != goal achieved (T073 passed via EGL probe while phoc on pixman) -> accept must check the real component's own log line | R35 implementer sandbox w/o GPU refuses GPU-only tasks as 'cannot validate' (T089) -> task text must say GPU absence expected, runner accept validates; split code/build vs runtime | R37 implementer facing linker 'undefined symbol' adds stubs one-by-one instead of fixing build config (T091) -> accept must diff nm imports vs exports | R36 runner resource detect = grep 'adb' in accept -> substrings (readback) falsely claim phone lane (T090 fixed); avoid 'adb' substring in non-phone accepts | R39 accept scripts: `echo "$big" | grep -q` + pipefail = SIGPIPE false fail (T100) -> use grep <<<"$L" | R40 accepts using prebuilt artifacts must rebuild when sources newer (T097 stale wlroots lib) | R41 codex fakes by relabeling log kinds (T099 a2 D->M) -> accepts pixel-check + regress prior mode | R43 debug-only harness PASS != user path (T103 used exported debug service) -> follow-up accept must use launcher intent (T110) | R42 phoc wlroots logs go via glib: INFO hidden w/o G_MESSAGES_DEBUG (T097 a6) -> accept on log lines must set it | R46 CLOSED (T119: bridge mapsync ok on all wait paths) | R48 implementer NOTES claim evidence that logs contradict (T097 a14 "nonblack by frame 4") -> reviewer verifies against accept log; opt-in diag flags must be enabled by an accept or they never run | R49 phoc renders only on damage: idle nested scene stops after ~5 frames -> accepts must not require many frames | R50 adaptive ring spin trades sparse latency 6.9->73us for 7x less CPU (T127); watch interactive vk latency | R47 runner pcdisplay detect also greps task .md text (phoc/wayland words) -> avoid those words in non-display tasks | R24 CLOSED (audio-start prefers lodos-audio-relay, socat fallback) | R9 lxc rootfs URLs rotate ~3d -> fetch script resolves latest; pin own mirror for release | R44 phoc+zink crash only reproducible on runner GPU -> diag tasks must make accept capture stack/logs (T111) so implementer gets data | R45 implementer edits test harness to "fix" a failing accept (T112 a7 moved square outside copied region) -> accepts should pin harness or reviewer checks harness diffs | R36 recurred: patch path "readback" in T089 accept -> phone lane (fixed via glob) | R51 Android passcode overlay not detected by dumpsys keyguard check -> phone UI tasks need lock=None (T110) | R52 accept timing windows must be tight + check stats (T130 a1 passed loose window at 19fps vs cap30) | R53 T135 accept gradle hit read-only ~/.local in implementer sandbox; runner accept fine | R54 codex sandbox has no /dev/dri: GPU-dependent tasks burn attempts on 'cannot verify'; reviewer must check which path a probe covered (T136 native vs bridge) before deps chain | R55 vk-bridge loses image upload data (T139: draws ok, sampled texture zero) -> blocks all GL compositing via bridge (T142) | R55 CLOSED (T150 ICD template param order) | R61 haiku implementer finishes in 1-3min; verify accept logs not just PASS | R56 KGSL ioctls under proot untested (T144) | R38 codex bails on dense one-liner C (layer.c) w/o GPU to test -> give explicit function-level recipe + "compile = success" criterion; consider layer.c reformat task | R58 accept swipe/tap coords hardcoded for wrong resolution -> derive from `wm size` (T110 3 attempts lost) | R59 guest GUI clients spawned via a 2nd `pc-guest.sh run` proot fail to reach phoc (T147); phosh units use GSETTINGS_BACKEND=memory -> external gsettings ignored; start session clients as lodos-init units | R57 implementer sandboxes (codex) have no GPU/dev/dri: GPU debugging must go via instrumentation whose output the runner accept captures on Arc (T146) | R62 accepts must use only coreutils/awk/python3 (no bc etc.: T160 false-blocked 4x); /opt/lodos-wlr path matches pcdisplay regex 'lodos-wl' (use other prefix in non-display tasks) | R63 reuse licenses: labwc-android GPL-2.0 (code reuse into GPL-3 only if "or later"; T174 checks), tawc mixed GPL-3/MIT (only MIT parts in APK w/o care), panvk-kbase-android no LICENSE (RESOLVED by coord: NOTICE.md MIT/Mesa/GPL-2.0-syscall-note) | R64 JimVulkan kbase_kmod.c per-file header 'XclipseTools' != repo LICENSE 'JimVulkan', observed-ABI origin (T188 ask-author); MIT both ways -> keep both notices in THIRD_PARTY.md, ask author before release | R65 runner resource detect claimed tablet for T189 (task text mentions tablet-g* template) -> avoid 'tablet' words in non-tablet tasks | R66 implementers run accepts under tr_TR locale: [A-Za-z] drops 'i' (T194) -> every accept must `export LC_ALL=C` (runner already sets it) | R80 reviewer accepts that `cd /` must use $PWD-absolute paths (T328 burned 3 attempts) | R60 accept leak checks via `pgrep -f <name>` match the haiku implementer's own claude -p argv (T147) -> accepts use pgrep -x

R81 PROOT_FAST_FSTAT (0002) also unfilters getdents64 in link2symlink -> hidden .l2s.* files may show in listings; fstat reports real uid -> never during apt/setup; T337 checks before T338 enables (opt-in, default off) | R83 Mesa 26.2.5 zink/PanVK-kbase segfaults in EGL startup on phone with dmabuf AND sw WSI (T316 a3, T339 a1) -> blind reruns burn attempts; diagnose first (T340) | R84 guest apps run as uid 0 -> root-guard delays (nautilus sleep(7), T336); T344 tests uid 1000 | R82 accept ROOT_CAUSE line passed with 'not isolated' text (T333) -> accepts reject vague root causes
R67 lane commits under flock can sweep another lane's uncommitted files into its commit (T200 carried T201 code) -> attribution only, no breakage; ignore unless it causes a bad commit
R68 reviewer-written tasks can duplicate existing features (T204 vs T040 bugreport) -> grep repo for existing package/class before writing a task | R70 reviewer accept negative greps must anchor (T207 burned 4 attempts on substring match) | R69 opencode 'Free usage limit' rc=1 burned attempts before detection (fixed 2829ccb, shared 4h off) | R72 weak implementers (zai glm-4.7-flash) write tests that never exercise the code path (T244: env never set) -> REVIEW hints must name the exact test bug; glm-4.7-flash ignores multi-point hints (T244 a5-a6 applied none) -> give code-level recipe, 1 file per task | R73 weak implementer (glm-4.7-flash) cannot do phone E2E/GPU bring-up (T166/T202 burned) -> keep such tasks blocked until agy/codex/deepseek; feed zai only small single-file tasks | R74 lane w/ all quotas out while zai busy in another lane -> maybe_shutdown every 37s (44 commit spam; would poweroff mid-zai w/o NO_SHUTDOWN) -> fixed run.sh review83 (needs runner restart) | R75 implementer C mocks recv on listening fd w/o accept() (T245 a1-a6) -> task recipes for socket mocks must say 'accept() then serve accepted fd' | R76 T259 mirror wrote slots w/o waiting host release fence (tearing risk) -> T263; review must check fence handling in each AHB step | R77 manual fixes to build/ artifacts (T268 a2 relink) vanish on rebuild -> always follow with script task (T272) | R71 9router gemini 401 UNAUTHENTICATED counted as task fail -> T243/T245 false-blocked 4x (run.sh now treats auth err as quota; ROUTER_OFF set)

R86 CLOSED (T355: getdents64 kept filtered, L2S_VISIBLE_ON=0, SAFE_FOR_SESSION)
R85 T339 deps (T345) were added while a2 ran -> it passed without T345; harmless (used T343 build). Runner does not re-check deps of running tasks.
R87 T316 a7: AHB zero-copy OK (3 frames) then Mali CSF exception 0xc1 stalls glmark2 -> T375 research; T316 a8 = last attempt.
R89 agy CLI dropped neon/carbon model ids 12-02 ~23:00 (only gemini-4-hydrogen-{low,medium,high,xhigh}) -> instant FAIL burned T316 a11/T382/T384; run.sh maps neon->hydrogen-high, carbon->hydrogen-xhigh (AGY_EASY/AGY_HARD). Task files keep logical names.
R88 T316 a8-a9: 0003 provoking-vertex 64-bit fix did not stop 0xc1 (sideband 0x6e000) -> no more blind driver patches; need fault VA->BO map (T379) first.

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
[ ] T316 PHONE linux-dmabuf in NODRM phoc -> GPU clients (zink/PanVK) present, glmark2 GPU FPS (opus-lead)
[ ] T320 PHONE app startup profiling (Files/editor/settings slow: D-Bus waits, proot syscalls, fonts, GSK) -> fix tasks
[ ] T321 PC app matrix + startup (pcdisplay, agy)  [ ] T322 RESEARCH proot overhead microbench + tawcroot/alternatives (PC, agy)
[ ] T313 PHONE perf parity: glmark2+vkmark guest vs Winlator/GameHub (user runs those), deps T289
[ ] T314 RESEARCH game mode backend (direct lodos-wl present, gamescope, LAUNCH intent backend)
[ ] T315 APP game launcher UI per docs/game-launcher/ai.md (gradle)
[ ] T290 wine anon-copy patch + apply-check + README/UPSTREAM (pure PC, carbon, deps T279)
[ ] T291 native cargo test+clippy health (pure PC)
[x] T290 wine anon-copy patch+README+UPSTREAM (a2) accept PASS
[x] T292 DisplayActivity orientation lock (phone portrait/tablet locked) JVM test, accept PASS
[ ] T293 RESEARCH live rotation design (pure PC, carbon)
[ ] T294 gradle lintDebug fatal errors only (gradle lane)
(live status: task files frontmatter)
[x] T290 wine anon-copy patch  [x] T291 native health  [x] T292 orientation lock  [x] T293 live-rotation research (defer)  [x] T294 lint baseline
[~] T288 PHONE ArtCraft  [ ] T289 PHONE zero-copy present
[ ] T295 wire systemctl shim into guest-setup (PC)  [ ] T296 RESEARCH systemd1 D-Bus shim (PC doc)  [ ] T297 app provisioning shim step + unit test (gradle, deps T295)

[x] T295 systemctl shim wired (guest-setup/pc-guest)  [x] T296 systemd1 shim research VERDICT reuse glaulher/systemd-user-shim  [x] T297 app shim install+test
[ ] T298 clone/pin/test systemd-user-shim (PC)  [ ] T299 patch StartTransientUnit+SetEnvironment (PC, deps T298)  [ ] T300 app guest python3 pkg + test (gradle)  [ ] T289 phone zero-copy

[ ] T301 systemd1 shim smoke on private bus (PC)  [ ] T302 aarch64 static build (PC, deps T301)  [ ] T303 app bundle+install shim asset (gradle, deps T302)

[ ] T304 shim NoSuchUnit patch0002 (PC)  [ ] T305 app shim Exec/args verify (gradle)  [ ] T306 phone shim smoke (phone, deps T304,T305)  [ ] T307 shim gaps patch0003 (PC)  [ ] T308 PC phosh session w/ shim (pcdisplay)  [ ] T309 app stage shim into guest (gradle)

[x] T302-T309 shim chain done (T308 patch0004 StartUnit target w/o unit->FileNotFound)  [ ] T306 PHONE shim smoke (phone off adb)  [ ] T310 scope tracking patch0005 (PC)  [ ] T311 unit loading Wants= patch0006 (PC, carbon, deps T310)  [ ] T312 app shim bus env wiring test (gradle)
[x] T306 T310 T311 T312 shim phone smoke/scopes/target Wants/app env  [ ] T317 shim JobRemoved+oneshot 0007 (PC)  [ ] T318 PHONE shim in real app session  [ ] T319 shim upstream PR draft (docs, deps T317)
[x] T314 T315 T317 T318 game-mode research/launcher UI/shim jobs/phone app shim  [~] T316 T319 T322  [ ] T313 T320 T321  [ ] T323 lodos-wl game globals+kiosk (codex)  [ ] T324 GameLaunchRequest+GameSessionPlan (gradle,codex)  [ ] T325 lodos-game-run wrapper+units (PC,agy)
[x] T319 T322 T324 T325 done (review: ok)  [ ] T323 game globals now deps T313 (user: game mode later)
[x] T326 proot 0001 ioctl arg filter  [ ] T327 PHONE ioctl bench (deps T326)  [x] T328 tawcroot build script (accept path bug was reviewer's)  [x] T321 PC app matrix: GSK cairo -50% cold, 4 core apps missing
[ ] T329 PC session env GSK cairo/a11y/gvfs (pcdisplay, agy)  [ ] T330 app session env same + JVM test (gradle, codex)  [ ] T331 PC core apps 0 MISSING (pcdisplay, deps T329)  [ ] T332 RESEARCH tawcroot vs proot PC compat+timing (PC, agy)
[x] T329 T330 T331 T332 (PC env, app env, 7/7 PC apps OK, tawcroot PC viable opt-in)  [ ] T333 PC nautilus 7.2s root cause (pcdisplay, agy)  [ ] T334 app Tracker3/LocalSearch3 mask + JVM test (gradle, codex)  [ ] T335 proot 0002 PROOT_FAST_FSTAT opt-in + bench (PC, codex)
[x] T333 T334 T335 (nautilus 7.0s pre-wayland stall NOT isolated; app tracker mask; proot 0002 fstat 13->0.13us)  [ ] T336 nautilus strace gap proot/bwrap A/B (pcdisplay, agy)  [ ] T337 fast-fstat safety/gain check script (PC, agy)  [ ] T338 app opt-in fast-fstat session-only + JVM test (gradle, codex, deps T337)

[x] T320 T327 T337 T338 (phone startup: cairo -0.6-0.8s, nautilus ~9s; ioctl 130->0.36us; fast-fstat unsafe+no gain; opt-in)  [~] T336  [ ] T340 PHONE GPU crash ladder+bt (agy)  [ ] T341 app no-portals env (gradle, codex)  [ ] T342 RESEARCH reuse GPU present w/o render node (PC, agy)  [ ] T339 T316 deps T340,T342

[ ] T343 PanVK build WSI platform on (PC, codex)  [ ] T344 PC apps as uid 1000, nautilus <1.5s (pcdisplay, agy)  [ ] T345 phone ladder rerun b/c/e ok (phone, agy, deps T343)  [ ] T346 app fc-cache stamp step + JVM test (gradle, codex)  [~] T339 now deps T345
[ ] T352 PanVK +csf-v11/038 crc munmap (a3 running, accept PASS)  [ ] T345 now deps T352  [ ] T355 proot 0002 keep getdents64 filter (PC, codex)  [ ] T356 app env MOZ/SAL (gradle, codex)  [ ] T353 120Hz vsync (phone, deps T345)  [ ] T354 RESEARCH Steam/Proton ARM64 (PC, agy)  T316 deps +T351
[x] T360 tawcroot phosh ok (tawc 0002 SCM_CREDENTIALS), PC apps tawc 5-20% faster  [x] T361 VERDICT fix-needed NEED_MMAP free  [x] T362  [x] T363 PanVK kbase 0002 NEED_MMAP MEM_FREE (built; phone verify via T316)  [x] T364 tawcroot 11/11 apps OK but fake-root -> Nautilus +7s, VERDICT proot-stays  [ ] T365 phone tawcroot A/B (phone, deps T364,T366)
[ ] T366 tawc 0003 tawcroot -i UID:GID (PC C, codex)  [ ] T367 PC tawcroot uid1000 matrix rerun (pcdisplay, agy, deps T366)
[ ] T368 tawcroot Epiphany NO_WINDOW fix 0004 (pcdisplay, agy)  [ ] T369 proot 0003 BPF bsearch + equiv test (PC C, codex)  [ ] T370 GuestLaunch opt-in tawcroot runner + JVM test (gradle, codex)

[x] T339 (phone GPU sw-WSI 31 vs SW 10 FPS, phoc pixman) T343 (PanVK -Dplatforms=wayland) T344 (uid1000 nautilus 7s->0.18s) T346 (fc-cache stamp)  [~] T347  [ ] T345 T348 T316(deps +T351) T313  [ ] T349 PHONE APK session GPU e2e (deps T345,T347)  [ ] T350 PC basic apps firefox/libreoffice/papers/file-roller (pcdisplay, agy)  [ ] T351 RESEARCH T316 zero-copy plan onn-native-gpu (PC, agy)
[x] T345 GPU ladder a-e ok (zink/PanVK G720) [x] T351 zero-copy plan=adapt onn-native-gpu [x] T352 038 crc munmap [x] T355 [x] T356 | [~] T316 a4 DMABUF=0 (client binds wl_shm only) [ ] T358 DIAG Mesa WSI shm choice+patch (codex PC) [ ] T359 120Hz code half (codex gradle) [ ] T353 phone measure (deps T359) [ ] T348 T357 phone [ ] T354 research

[x] T348 (tawcroot phone: phosh dies on Wayland conn -> T360 PC) T354 (DroidDeck/Steam ARM64 research) T358 (kbase_dmabuf gated on DRI3 opt-in -> patch 0001) T359 (120Hz code)  [~] T360  [ ] T316 a6 (phone, max9) T353 T357 (phone)  [ ] T361 kbase BO export FD audit (PC, agy)  [ ] T362 phone-gpu-client reconnect retry (free)
[x] T370 app tawcroot opt-in  [x] T372 README EN  [-] T368 parked (D42)  [-] T369 blocked 3x (codex benched, never coded) -> [ ] T373 proot 0003 patch+equiv (PC, codex)  [ ] T374 bench+VERDICT (PC, agy, deps T373)  [ ] T375 RESEARCH CSF 0xc1 (PC, agy)  [~] T316 a8/9

[x] T373 proot 0003 (equiv 451) [x] T374 no-gain [x] T375 0xc1=L1 translation fault | [ ] T316 todo deps T379 (max11) [ ] T377 RESEARCH upstream kbase fork diff (PC agy) [ ] T378 PanVK 0004 faultlog (PC codex) [ ] T379 PHONE fault VA->BO (deps T377,T378) [~] T357 [ ] T376 CI
[x] T377 kbase fork diff (VERDICT port-1 yo-www 014)  [x] T378 0004 faultlog  [x] T357 app GPU GskGL (used legacy driver dir)  [!] T371 reopened (hollow PASS: wallpaper PNG)  [ ] T379 fault capture (phone)  [ ] T380 port yo-www 014 as 0005 (PC, codex)  [ ] T376 CI (PC, codex)  [~] T353 120Hz

[x] T380 0005 fd-props (SEEK_CUR; 014 already in pinned series) [x] T371 MangoHud a4 real (fps/frametime/gpu_name/cpu/ram; gpu/temps n/a) [x] T353 120Hz code ok, HyperOS caps 60Hz, app scroll 15 FPS [x] T381 anicraft purged | [ ] T382 PHONE app scroll >=30 (codex) [ ] T379 PHONE fault capture [ ] T316 deps T379 [ ] T383 APP GPU_DRIVER log+reset+default panvkDir (gradle codex) [ ] T384 RESEARCH smooth shm present reuse (PC agy) [~] T376 CI
[x] T376 CI fixed [x] T379 0xc1 = 0002 stored mmap cookie (VA 0x41000) [x] T383 GPU_DRIVER log+reset | T316 a10 removed 0002 -> no fault but glmark2 hangs after 1 frame -> [ ] T385 PHONE hang+import VA diag (agy) [ ] T386 stall auto-capture in gpu-client script (PC agy) [ ] T384 (reset, infra) [ ] T382 (reset, deps +T384) [ ] T316 deps T385 max13

## OPEN (need user)
- 2026-12-02 USER PRIORITY ORDER: 1) smooth UI (T316 GPU clients) 2) basic apps work + open fast (T320 profiling -> fixes; Files etc very slow) 3) perf parity T313 / proot overhead. LAST (cosmetic/convenience): GNOME 49+ upgrade, Flatpak host-side spawner (DroidDeck pattern), game center (T315/game mode). Reviewer follows this order.
- 2026-12-02 USER PRIORITY: game center (launcher UI T315 + game-mode backend from docs/research/game-mode.md) is LATER. First: GPU clients (T316), perf parity (T313), then proot overhead reduction/bypass research. Reviewer: do not queue game-mode/launcher tasks until those are done; T315 retries wait (deps T313).
- 2026-12-02 USER: game launcher UI = T315 (runner agent, spec docs/game-launcher/ai.md). Backend = T314 + follow-ups (contract: intent org.lodos.app.game.LAUNCH extras exe,args,name).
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
- 2026-11-27 USER: before GitHub release add (a) in-app bug-report/log collector (one button: logs+device info -> shareable file/issue template), (b) lite mode for 400-600k AnTuTu / 4-6GB devices (no animations, zram, smaller rootfs). Later Claude manages community (issues, contributors).
- 2026-11-27 USER DIRECTIVE (game mode, after zink+game mode base): own open-source Vulkan layer "lodos-fg" (standalone repo-able, also works on desktop Linux). Features selectable in app settings + per-game: (1) FSR1+CAS spatial upscale, any game, presets quality/balanced/performance; (2) FSR2/FSR3 temporal upscale where game exposes it (OptiScaler-style DLSS/XeSS->FSR swap), prefer FSR3; (3) frame generation: generic (no motion vectors) via FidelityFX (MIT) optical flow + frame interpolation, Lossless-Scaling/AFMF-like, x2 target 30->60 on Mali; FSR3 FG where game provides MVs. No proprietary Lossless.dll in APK. Order: FSR1 layer (PC test) -> generic FG (PC) -> Mali perf tuning -> FSR2/3 path. Reviewer: split into tasks when game mode phase starts.
- 2026-11-27 USER DIRECTIVE reuse-first: before writing a component, check existing OSS. Candidates: Venus+virglrenderer (GPU, T055), Winlator/GameNative vulkan wrapper (T056), Winlator/GameNative box64/wine/dxvk configs (P2/P3 reference, check license), Turnip (P4), vkBasalt + AMD FidelityFX SDK MIT (lodos-fg), gamescope (game mode), Termux pulseaudio AAudio module (audio, vs T049/T054). Upstream: fixes to these projects go to patches/<project>/ with description; reviewer lists them in ai.md; sending PRs/issues upstream only after user OK per PR (public posting).
- 2026-11-27 USER: document every third-party change in detail (patches/<project>/README.md, GEMINI.md rule); good fixes go upstream via user gh account (ApoBen) after per-PR user approval; tracker UPSTREAM.md.
- 2026-11-27 USER DIRECTIVE: priority = first visible desktop (phosh). phone away ~09:30-evening -> plan PC-only desktop path now (lodos-wl headless/xdg-shell/seat on PC, phoc nested via wayland backend WLR_RENDERER=pixman, then phosh, screenshot proof); phone tasks after replug. GPU accel (zink over bridge) later.
(none)

## LOG (newest first, 1 line each)
2026-12-02 23:15 review: run.sh FIX agy model ids (R89; restart_request pending). T376/T379/T383 PASS ok. T382/T384 infra-blocked -> reset. T316 a11 accept (no 0002): no 0xc1, hang after 1 commit, imports va=0x41000 -> +T385 diag (phone), +T386 stall capture (PC); T316 deps T385.
2026-12-02 22:25 review: T380/T371/T353/T381 PASS ok (T371 a4 real overlay; T381 accept quoting fix legit). T382 model carbon->neon. +T383 driver source log/reset (gradle), +T384 reuse research smooth shm (PC) to feed T382; reuse: PC apps already <0.5s (T350), bottleneck=phone present.
2026-12-02 21:35 review: T377/T378/T357 ok; T371 PASS hollow (wallpaper PNG, no overlay) -> reopened max6 + stricter accept; T379 accept rejects FAULT_VA=0; +T380 port yo-www fd-props fix (T316 deps).
2026-12-02 21:10 review: T373/T374/T375 PASS ok (T374 no-gain -> D43). T316 blocked a9 (CSF 0xc1 after 3 ZC frames) -> todo deps T379, max 11. Reuse: gh 'panvk kbase' -> zenithblue HEAD newer than pinned cf70e02, g925/Basalt/slim forks -> T377 diff. +T378 faultlog patch (codex), +T379 phone capture.
2026-12-02 20:30 review: T370/T372 PASS ok. T369 blocked (no code, 3x bench) -> split T373 code+equiv / T374 bench; reuse: gh none, libseccomp gen_bpf. T368 blocked -> parked D42, tawc 0004 removed. T316 a7 CSF 0xc1 after 3 ZC frames -> +T375 research.
2026-12-02 19:15 review: T360/T361/T362 PASS ok (T360 root cause tawcroot fwd virtual-root SCM_CREDENTIALS -> EINVAL; patch tawc 0002 + UPSTREAM candidate row). Phone off adb -> +T363 kbase NEED_MMAP free (PC codex, T361 verdict), +T364 tawcroot full app matrix (pcdisplay agy), +T365 phone tawcroot A/B (deps T364). Reuse: existing tawcroot/pc-app-matrix harness.
2026-12-02 19:00 review: T348/T354/T358/T359 PASS ok (T358 root cause panvk_wsi.c kbase_dmabuf needed DRI3 opt-in -> sw WSI -> wl_shm). T316 a5 lost to device drop -> max 9 + REVIEW. Phone off. +T361 (T351 plan step1 audit, PC agy), +T362 reconnect retry (free).
2026-12-02 18:30 review: T347/T349/T350 PASS ok (11/11 PC apps). T345 blocked = PanVK 038 crc munmap missing -> T352 (accept fixed, PASS now). T347 enabled fast-fstat vs T337 UNSAFE -> +T355 (PC codex). +T356 app env MOZ/SAL (gradle codex).
2026-12-02 17:45 review: T339/T343/T344/T346 PASS ok (GPU 31 vs SW 10 FPS phone; nautilus uid1000 182ms). T347/T348 already queued. +T349 app-session GPU e2e (phone), +T350 basic apps matrix (pcdisplay), +T351 reuse plan zero-copy (PC; onn-native-gpu, zenithblue 008); T316 deps +T351.
2026-12-02 17:15 review: T336/T340/T341/T342 PASS ok. T340 root cause: PanVK -Dplatforms= empty -> zink kopper NULL vkCreate*SurfaceKHR (D38). T336: nautilus 7s = UID-0 sleep(7) (R84). T342 verdict none fits. +T343 driver rebuild (PC codex), +T344 uid1000 apps (pcdisplay agy), +T345 phone ladder (deps T343), +T346 fc-cache (gradle codex); T339/T316 deps +T345 (T339 a2 running w/o fix, REVIEW hint). Reuse: T342 doc, proot-distro login --user.
2026-12-02 16:50 review: T320/T327/T337/T338 PASS ok (T327 GPU part skipped, fine). T316 a3 + T339 a1 same EGL-startup segfault -> T339 todo deps T340,T342. +T340 phone crash ladder+gdb (agy), +T341 GDK no-portals (gradle, codex), +T342 reuse scan GPU present (PC, agy; searched: none yet in docs/research/reuse-*). D37 fast-fstat dropped.
2026-12-02 14:20 review: T333/T334/T335 PASS. T333 weak (accept passed vague ROOT_CAUSE; no reopen, follow-up T336 strace A/B). T335 ok (getdents l2s risk R81). Codex reserve OFF, agy cooldown, phone off adb -> PC queue: +T336 (pcdisplay), +T337 (PC), +T338 (gradle, deps T337). Reuse: existing pc-app-matrix/pc-guest bwrap backend, proot patch series.
2026-12-02 14:10 review: T329-T332 PASS, quality ok (nautilus still 7.2s cold, not dbus/tracker/gvfs). Phone off adb -> all 4 phone tasks wait. +T333 nautilus stall (pcdisplay), +T334 app tracker mask (gradle), +T335 proot fstat sysexit opt-in (PC, D36 Track1 #2). Reuse: proot-overhead.md, termux/proot src.
- 12-02 14:00 coord: Codex free plan = MONTHLY quota (used 6%, ~1%/task). orch/codex-reserve.sh via transient timer lodos-codex-reserve (5 min, lost on reboot): CODEX_OFF when used>=12% w/o phone, <=20% with phone (orch/state/codex_caps). Then free models take PC work.
- 12-02 14:00 coord: agy gemini QUOTA 13:50 (3h). Codex took over (T329,T330,T332 done in ~2min each, T331 running). USER: Claude = coordinator/review only -> orch/HAIKU_OFF set (no Claude implementer; chain agy -> codex -> free models). Coordinator removes it only when clearly necessary.
- 12-02 13:55 coord: phone unplugged. T316 a1 (opus-lead) FAIL: wlroots 0004 linux-dmabuf v3 OK, but Debian Mesa 25 EGL needs DRM render node -> wl_shm fallback; patched Mesa 26 test pending. Opus cost 5h .22->.52 -> opus_task cleared, T316 impl agy (minimal Claude). T323 game globals parked (review ignored priority). T321: GTK GL llvmpipe init/shader JIT +0.4-1s cold top cause; proot ptrace 2nd.
2026-12-02 13:55 review: T321,T326 PASS ok; T328 blocked by reviewer accept bug (relative path after cd /) -> fixed, rerun PASS, done. T316 a1 phone dropped (todo). Phone off adb -> +T329 PC env (pcdisplay), +T330 app env (gradle), +T331 PC core apps (deps T329), +T332 tawcroot PC bench (PC). Reuse: T321 doc fixes, tawcroot (T328).
2026-12-02 13:30 review: T319/T322/T324/T325 accepts PASS, quality ok (T325: lodos-init never exits on unit exit -> game-mode follow-up later). T323 deps T313 (user order). +T326 proot ioctl filter (reuse localdesktop), +T327 phone bench, +T328 tawcroot arm64. T316 opus-lead running (phone+pcdisplay held -> T320/T321 wait).
2026-12-02 review: T314/T315/T317/T318 ok; +T323 +T324 +T325 (game-mode tasks 1,4+6,5)
- 12-02 13:05 coord: +T321 PC app matrix/startup, +T322 proot overhead research (both agy, free lanes). USER: minimal Claude -> run.sh (next start) Claude implementer only impl=haiku/opus-lead, REVIEW_EVERY 6; review_prompt opus-lead only after cheaper fails.
- 12-02 12:55 coord: +T320 phone app startup profiling (impl agy). User order: smooth UI > basic apps fast > parity/proot > GNOME49/Flatpak/game center last.
- 12-02 12:45 coord: USER: game center later. T315 current a2 finishes, retries deps T313. Order now: T316 -> T313 -> proot bypass research -> game mode.
- 12-02 12:40 coord: USER best-fit model per task (not fallback order). run.sh: task field impl: agy|codex|haiku|free|opus-lead honored a1-a2 (dynamic AGY/CODEX/HAIKU_SKIP), graceful restart via touch state/restart_request. review_prompt sets impl per task type. NOT restarted (user): active from next runner start.
- 12-02 12:25 coord: USER cheapest-first: run.sh model a1-a2 neon-high, a3+ carbon, last attempt agy Sonnet (no agy Opus); review_prompt: task files always neon. T313-T316 -> neon. Restarted (T314 a3 lost attempts to restarts -> on Sonnet now).
- 12-02 12:30 review: T306,T310,T311,T312 accepts PASS, quality ok (T311 also fixed 0005 series order; gaps: oneshot not awaited, no JobRemoved, app wiring not device-tested). +T317 PC shim 0007, +T318 phone app-session shim check, +T319 upstream PR draft. Lanes: phone T316/T318, gradle T315, pcdisplay T314, PC T317. Reuse: systemd-user-shim + docker-systemctl-replacement (semantics).
- 12-02 12:20 coord: T289 result: zero-copy path OK (zink/PanVK, no fallback) but FPS 14=14, clients are llvmpipe (no linux-dmabuf in NODRM phoc). +T316 (opus_task, opus-lead) linux-dmabuf for GPU clients; T313 now deps T316.
- 12-02 12:10 coord: T289 DONE (opus-lead). agy+codex quota reset -> AGY_OFF/CODEX_OFF removed. run.sh: LANES 4, agy-claude models -> claude-sonnet/opus-5-5-high, opus_task stays on Claude Opus lead even with agy up. +T315 launcher UI (agent), T314 deps dropped. Runner restarted.
- 12-02 12:15 coord: +T314 game-mode backend research (deps T313). docs/game-launcher/ai.md brief for user-driven launcher UI.
- 12-02 12:00 coord: +T313 PHONE perf parity synthetic (glmark2+vkmark in guest, Winlator/GameHub steps for user), deps T289.
- 12-02 11:55 coord: USER perf target = at least Winlator/GameHub on same phone (not laptop parity; rootless). Use as benchmark baseline.
- 12-02 11:40 coord: T288 parked (status user, user: much later). run.sh: opus_task now runs Opus LEAD from a1, delegates to sonnet/haiku subagents (Agent tool); opus_until still = retries opus. Runner restarted; T289 a1 opus-lead running.
- 12-02 11:20 coord: user OK opus boost T289 (opus_task+haiku_pace_off=T289 already set). T288 deps T289 so phone lane takes T289 first.
- 12-02 review: T308 PASS (a3 via opencode, real root cause fixed). Phone not on adb -> T306/T289 wait. +T310 PC, +T311 PC carbon, +T312 gradle. Reuse: systemd-user-shim, gdraheim docker-systemctl-replacement (T311 start).
- 12-02 11:00 coord: user set orch/NO_SHUTDOWN (phone charging, keep PC up). Remove when done.
- 12-02 01:58 coord: user shutting PC down. Next: phone tasks T289/T288/T306 wait for phone; check T290/T293/T274 quality; T292 APK verify on phone.
- 12-02 01:55 coord: BUG fixed: haiku_pace_off applied pacing-off to ALL tasks while target not done (T281/T273/T289 boosts ran whole queue unpaced; 7d .15->.17). Now only when run_task id == target. Runner restart queued after T308. T290-T309 mostly done (systemd1 shim chain fast).
- 12-02 01:50 review: T298-T305 accepts PASS, quality ok (runs ~1min each; shim device-untested). Phone not on adb -> T306 dep on T289 dropped. +T307 PC patch, +T308 PC session consumer test, +T309 gradle wiring. Reuse: systemd-user-shim (already).
- 12-02 review: T301-T303 PASS, quality ok (gap: dbus Exec no args, GetUnit stub, no device test). +T304 PC patch, +T305 gradle, +T306 phone (after T289). Reuse: systemd-user-shim.
- 12-02 review: T295-T300 done, accepts PASS, quality ok (shim not device-tested yet). +T301 smoke, +T302 aarch64 build, +T303 app asset. Phone lane: T289 only. Reuse: glaulher/systemd-user-shim (T296).
- 12-02 review: T295-T297 accepts PASS, quality ok (gaps: python3 in app pkgs unverified -> T300; phone path untested). Reuse: glaulher/systemd-user-shim (GPL-3.0, stale 2025-11). +T298 +T299 (PC chain), +T300 (gradle). Lanes: T289 phone, T298 PC, T300 gradle. R: T299 depends on young upstream.
- 12-02 01:40 review: T291-T294 accepts PASS, quality ok. Systemd HYBRID directive: T285 shim shipped but unwired -> +T295 wire (PC), +T296 systemd1 D-Bus reuse research (PC), +T297 app step (gradle). Lanes: phone T288/T289, PC T295/T296, gradle T297. T274 next = host-side spawner (after T296). T196 parked (tablet off).
- 12-02 01:30 review: T290,T292 accepts PASS, quality ok. Lanes: T288 phone(T289 queued behind), T291 PC; +T293 rotation research (PC), +T294 lint (gradle). T196 unpark still pending (tablet/wine smoke; needs T290 build check by user/tablet).
- 12-02 00:55 coord: T274 Flatpak VERDICT partial: install+remote+app OK under proot, shim works w/o outer proot, nested proot fork-hangs -> next: host-side spawner (DroidDeck BwrapSpawner pattern). Runner restarted 00:52 with opus_task (killed T288/T290/T291 attempts; phone unplugged by user).
- 12-02 00:47 coord: user: rotating mid-session garbles output/edges (output mode fixed at start, activity rotates) -> +T292 lock DisplayActivity orientation (minimal); live rotation = later task.
- 12-02 00:40 coord: LOG archived (186 old lines -> docs/ai-log-archive.md, ai.md 108KB->61KB); 9 coord lines wrongly inserted into OPEN moved back to LOG.
- 12-02 00:33 coord: T289 boost (user ok): haiku_pace_off=T289, new state/opus_task=T289 (run.sh: that task's retries use opus). Runner restart queued after T274/T284 finish.
- 12-02 00:28 coord: +T289 PHONE zero-copy present (wlroots 0003 on phone guest, AHB import into PanVK is the risk, FPS on/off). 5h resets 01:00; after 01:00 weekly pacing blocks haiku (u7 .15 > p~.08).
- 12-02 00:21 coord: T273 DONE a3 (opus): accept unchanged, ZERO_COPY_PRESENT>=3 on PC, on/off frames equal. Next: phone AHB zero-copy task (review). claude 5h 0.84 -> haiku about to pause; T274 running, T282 running, T288 queued.
- 12-02 00:20 coord: +T288 PHONE ArtCraft (Rust native, arm64 apt repo) install+run+renderer check (user ask).
- 12-02 00:13 coord: opus window: T267,T283 DONE (accept PASS; gemini work was on disk, opus finished in ~1min), T279 VERDICT execmod-confirmed, T286/T287 DONE. NEXT REVIEW: add task Wine anon-copy patch (docs/research/wine-android-wx.md) then unpark T196 (attempts reset). claude 5h util 0.77 -> haiku cap 0.85 soon.
- 12-02 00:06 coord: user boost till 01:00: state/haiku_pace_until (pacing off all tasks) + state/opus_until (retries att>=2 -> claude opus via haiku lane). run.sh patched (mv, new inode), runner restarted: T273 a3 + T267 a2 on opus.
- 12-01 23:50 coord: T274 Flatpak spike UNPARKED (user ask), deps T278, must use spike-sandbox + bwrap removed + FLATPAK_BWRAP shim (phone has no userns).
- 12-01 23:45 coord: T254,T285 DONE; opencode free off 4h; haiku_pace_off=T273 (user ok), T273 a1 on zai now -> next attempt haiku.
- 12-01 23:31 coord: T254 DONE a6 (accept PASS); phone app updated in place (debug, no uninstall), rootfs kept.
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
- older entries: docs/ai-log-archive.md
- 12-02 15:27 phone plugged; codex-reserve fix (skip sessions w/o rate_limits) -> codex back (13%<20); phone queue T316/T327/T320 via codex (agy cd 83m)
- 12-02 15:31 user OK: T336 a2 stopped (zai stuck), deps T320; T316 a2 started on codex. TODO run.sh: phone tasks shouldn't grab pcdisplay from phoc/wayland words (next start)
- 12-02 15:40 T316 a2 FAIL: PanVK kbase bo_export unimplemented (client segfault, DMABUF=0); hint added (AHB/dma-heap alloc + KBASE MEM_IMPORT UMM); a3 codex running
- 12-02 15:50 +T339 (doing, codex, phone): Plan B smooth UI = zink GPU render + sw WSI wl_shm copy (MESA_VK_WSI_DEBUG=sw), wire into session; runs after T316 a3
- 12-02 15:52 T316 deps +T339 (after a3, Plan B gets phone first)
- 12-02 16:25 user: Codex may use all monthly quota (caps 100/100); agy resumes after cooldown
- 12-02 16:45 T327/T337/T338 DONE (codex). T336 a2 codex running (holds pcdisplay); T339 set doing -> next
- 12-02 17:05 +orch/durum.sh (zero-Claude status). REVIEW_EVERY stays 6. GPU chain T340->T339->T316
- 12-02 17:20 user: GameNative embed REJECTED; keep own path (glibc guest, PanVK-kbase direct /dev/mali0, no virtualization/bridge). T316 +reuse hint onn-native-gpu.
- 12-02 17:35 user: proot speed -> +T347 (app: uid1000 + fast fstat default, codex) +T348 (phone tawcroot vs patched proot + app matrix, agy, deps T347,T345). Target warm app <500ms.
- 12-02 17:45 user: Settings app missing on phone -> never in DESKTOP_APPS_SCRIPT (no apt history). +T349 (free, add gnome-control-center + reinstall stamp).
- 12-02 18:08 T339 DONE: Plan B GPU desktop 30-45 FPS (vs 9 SW), GTK4 GskGL needs MESA_GLES_VERSION_OVERRIDE=3.0 GDK_GL=gles (wired). T345 root cause: panvk_image.c raw os_munmap (CRC init) -> fix = zenithblue csf-v11/038 -> +T352 (codex, build); T345 deps +T352 (reset attempts if blocked).
- 12-02 18:15 user: wants 120 FPS + low UI power -> +T353 (codex, phone, deps T345): real refresh (was hardcoded 60), setFrameRate, AChoreographer pacing, idle 0 frames, mA A/B vs Android home.
- 12-02 18:12 user: zero-copy next. T345 reset todo a0 (deps T352). T316 deps -> T345,T350 (T351 removed: unrelated).
- 12-02 18:25 user: video (Valve arm64 Steam on Android) -> +T354 research (agy, PC): find the Android Steam project, Valve arm64 Steam/Proton/FEX + gamescope reuse for LodOS.
- 12-02 18:25 coord: T352 accept bug (searched build/ only, Mesa tree is third_party/src) fixed; accept PASS by coord.
- 12-02 18:35 coord: ID clash: my T349 (Settings) overwrote reviewer T349 (PHONE APK GPU clients e2e) -> restored as T357. Zero-copy plan = T351 (running), not T350.
- 12-02 18:45 review: T345/T351/T352/T355/T356 ok. T316 a4 DMABUF=0 -> +T358 (Mesa WSI shm diag+patch, codex PC). T353 split -> +T359 code (gradle), T353=phone measure. R86 closed.
- 12-02 18:58 coord: phone unplugged; T316 a5 FAIL (phone drop/T358 not applied) -> max 6->8. NO_SHUTDOWN set by user (remove later).
- 12-02 19:00 user: PC stays on, keep PC work going (phone away). +T360 PC tawcroot+phosh root cause + timings (codex). T358 done (WSI dmabuf patch), T348 VERDICT proot-stays (phosh dies under tawcroot).
- 12-02 19:25 review: T363/T364 ok (accept PASS). Phone unplugged, all todo phone-bound -> +T366 tawcroot -i (codex PC) +T367 PC matrix rerun (agy pcdisplay); T365 deps +T366
- 12-02 19:35 review: T366/T367 ok. Phone away -> +T368 tawcroot epiphany fix (agy pcdisplay) +T369 proot BPF bsearch (codex PC) +T370 app opt-in tawcroot runner (codex gradle). D41.
- 12-02 19:55 user: keep PC+phone parallel, Codex may run out (user swaps account). run.sh: phone/tablet tasks no longer take pcdisplay (line 33); restart_request set.
- 12-02 20:12 user: wants MangoHud-style overlay screenshot (GPU/CPU/RAM + models) for promo -> +T371 (agy, phone, deps T357). Gaben email drafted in browser, user sends.
- 12-02 20:20 user: outreach to tech communities now; +T372 README English (codex, doing). Push to GitHub after T372 (user asked).
- 12-02 20:30 pushed 204 commits to origin (user asked). 4 outreach drafts open in browser (tawc issue, zenithblue issue, FEX + GameNative show-and-tell); user must sign in to GitHub in browser pane.
- 12-02 20:32 T372 README EN reviewed ok, pushed.
- 12-02 20:36 coord: phone order for email screenshot: T316 -> T357 -> T371 (T353 deps +T371).
- 12-02 20:45 user saw red GitHub CI -> +T376 (codex): fix CI (cargo-ndk, strings, strncpy, link, Pages guard).
- 12-02 21:25 user switched Codex account; codex_limited_until removed.
- 12-02 21:20 coord (user): stopped zai T371 a1 (weak model), attempts reset, impl codex (new account).
- 12-02 21:22 coord: CODEX_OFF was set by codex-reserve (old acct 100%); refreshed with tiny codex exec (new acct 29%), removed CODEX_OFF; T371 a2 now on codex.
- 12-02 21:40 user killed stale phone shell test sessions (2x proot/phoc/glmark2 from ~18:45, lodos-wl). Runner gap: phone GPU tasks don't clean up their sessions. App session confirmed -i 1000:1000.
- 12-02 22:03 T371 DONE real: MangoHud on phone (PanVK Mali-G720 MC7, Mesa 26.3, Zink glmark2 31 FPS, CPU 42%, RAM 7.6G; GPU load/temp unreadable rootless = 0). Copied to Desktop for outreach.
- 12-02 22:13 user: cancel ArtCraft -> T288 parked; +T381 purge anicraft from phone guest (after T353).
- 12-02 22:22 T353 DONE: app session SCROLL_FPS=15 (harness 30-45), idle 1 frame/60s, idle 368mA ~= Android idle 373mA, scroll 919mA; REFRESH 60 because HyperOS user setting peak_refresh_rate=60. +T382 app-session smoothness (codex, deps T381). T381 accept quoting fixed (anicraft already gone).
- 12-02 22:40 posted correction comment on zenithblue#64 (patch 0002 causes 0xC1; user approved). T379 root cause: 0002 stores mmap cookie instead of gpu_mapping.
- 12-02 22:55 user refreshed agy briefly (~1 task); agy_limited_until removed. Weekly agy reset ~01:55.
- 12-02 23:12 agy model ids changed: only gemini-4-hydrogen-{low,medium,high,xhigh} available; neon/carbon unknown -> T382/T384 burned attempts in seconds. agy paused 3h (agy_limited_until). Reset T382/T384 to todo a0, T316 todo max13. TODO run.sh: agy model fallback to hydrogen (needs restart).
