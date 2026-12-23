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

D36 proot overhead (T322): Track1 patch proot (Android ioctl arg filter from localdesktop GPL-3, then BPF bsearch/fstat audit); Track2 tawcroot (MIT) opt-in backend after arm64 bench+compat matrix; proot stays default (SUPERSEDED 12-06, see D44)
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
D41 2026-12-02 T367: tawcroot -i 1000 = 10/11 PC apps, 25-50% faster than proot (nautilus 142 vs 172ms, settings 219 vs 397); proot stays default until Epiphany fixed (T368) + phone A/B (T365); app opt-in runner T370 (SUPERSEDED 12-06, see D44)
D43 2026-12-02 proot 0003 BPF bsearch: equiv OK (451) but T374 no measurable gain -> kept applied, proot seccomp perf work closed.
D44 2026-12-03 T365 phone: tawcroot GUI app launch 35-55% faster than proot -> wire as user setting default off (T393); default flip after full-session phone test. DONE: default ON since 2026-12-06 (T451, 7bac3837); phone checked 12-22: no fast_runner entry = default ON. proot only for apt/dpkg/setup, or when the user turns the switch off.
D48 2026-12-03 user: games/Wine/DXVK on Mali = vk-bridge (system Mali driver, Vortek-like; GameHub Hades ~80 FPS on this phone via system driver). Desktop stays PanVK (D30). Per-game/app driver choice later; A/B PanVK vs bridge on same game in T313.
D50 2026-12-03 user: ONE app org.lodos.app (no games flavor). targetSdk 28 until Play release (wine W^X like Winlator); Play later = wine patch T290 + targetSdk 35. (T416)
D45 2026-12-03 phone smoothness: measure stage profile (T396) before any more fix attempts; GTK Cairo SHM path acceptable for T394 while PanVK ngl OOMs (T397)
D42 tawcroot Epiphany NO_WINDOW = known limitation (opt-in runner only); tawc 0004 CLONE_FS removed (ineffective). T368 parked. (tawcroot is the default since 12-06, see D44)

D46 2026-12-03 T394 SHM scroll: stop env/scale tweaks; fix lodos-wl serial pipeline (sync copy before frame-done) via T401 async copy
D49 2026-12-03 user: sideload `games` flavor (org.lodos.app.games, targetSdk 28, W^X like GameNative legacy) next to `play` (35); games demo = GameNative wine/dxvk + Debian glibc Box64 (T407-T412) — SUPERSEDED by D50 (one app)
D47 2026-12-03 Flatpak path = vendor Droid-Deck/DroidDeck droiddeck-bwrap (GPL-3) + host-side sibling-proot spawner (T403); no own bwrap rewrite
D52 2026-12-03 user: stop re-deriving what GameNative/Winlator already solved. Vendor com.winlator.* + native cpp from GameNative f674209 (GPL-3) unchanged as :winlator module (T439); phone winecfg via their XServer view in GameActivity (T440); Hades T410 on top. Supersedes T409 script path and D51 display (Xwayland game mode = later optimization).
D51 2026-12-03 user: Hades FIRST. Game mode = no phoc/phosh: rootful Xwayland -shm directly on lodos-wl, GameNative bionic wine (app uid, no proot) via DISPLAY; Vulkan = GameNative's own system-driver wrapper (D48 path; glibc vk-bridge ICD doesn't fit bionic wine). T391/T419 parked, T409 dep T417 removed.
D52 2026-12-03 game display (T422): path C = game-mode Xwayland -extension MIT-SHM + MESA_VK_WSI_DEBUG=sw (Mesa put_image present, render stays on system Mali via GN wrapper; CPU copy accepted for demo). Zero-copy later = GN-style DRI3 AHB (modifier 1255) server (option A/B).

D53 2026-12-09 review: Claude implementer (haiku) removed from todo tasks -> codex; blocked tasks with no root cause -> hold (no blind retry); phone fail -> diagnosis task first (T562)

## HARD LIMITS (unsolvable rootless)
real systemd; flatpak/snap/docker/podman (no userns); kernel anticheat; VA-API hw decode; raw sockets/<1024 ports/vpn/kmods; direct usb/bt; 16K-page devices problematic (future)

## RISKS
- R107 12-11 T627 site/README images (docs/site/img/*.webp, docs/readme/hero.png) not visually reviewed by headless coord; check avatar/friend-list privacy before push.
- R106 12-11 gradle lock is per-task detection (accept greps gradlew); implementers that build in phone-only tasks race other lanes (T632 a2 KSP FileNotFound). Phone tasks that rebuild the APK must call gradlew in accept or declare it.
- R-vendor: 51a2a108 swept vendor-closure WIP; T576 reverted it. android/winlator builds at HEAD; vendor closure (html5/libarchive deps) still absent -> phone Steam path needs it re-run later under own task.
- R-BUILD 12-10: commit 51a2a108 ("T520 wip a1") deleted 101 android/ files (Steam/gamenative) -> :winlator KSP MissingType, HEAD does not build; blocked T469/T483/T500/T506/T572. Fix queued T576 (restore from 51a2a108^, not stub). Watch: vendor-closure/steam-closure tasks must not prune android/ again.
R82 phone absent from adb at 14:30 -> phone lane (T394,T390,T391) idles; PC lanes T400/T401/T402 keep runner busy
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
R90 E2E tasks spanning driver+compositor+app+perf (T389) block 5x on whichever piece is missing -> split per component with own accept.
R91 keeper.sh BlackActivity covered DisplayActivity -> black screencaps in T382/T394/T395 (fixed 12-03: brightness only when DisplayActivity on top)
R88 T316 a8-a9: 0003 provoking-vertex 64-bit fix did not stop 0xc1 (sideband 0x6e000) -> no more blind driver patches; need fault VA->BO map (T379) first.
R93 codex re-hollows after REVIEW (T401 a6 redefined struct in test mod) -> accept must count struct defs + check call site arm, give code recipe
R92 hollow unit tests: implementer tests std primitives/helpers instead of the code path (T401 a2 simulated_frame_done) -> accepts must check the real call site (non-test caller analysis) + tests referencing the real type

R94 reviewer accept wrote a forbidden-literal grep over orch/accept that matches itself + old accepts (T408 4 attempts burned) -> exclude own file; aapt2|grep -q + pipefail recurred (R39) -> here-strings

R95 12-03 16:45 no implementer: codex cooldown ~21:43, AGY_OFF/AGYC_OFF (OAuth), HAIKU_OFF -> only zai runs; game tasks held for phone -> queued PC tasks wait for agy login/codex
R96 T391 a1 re-added play/games productFlavors (reverting D50/T416) -> coord reverted 12-03; phone accepts now reject productFlavors | R39 recurred in T416 accept (aapt2|grep -q) -> fixed
R97 12-03 18:51 phone off adb again: T409 a1 burned; PC lanes T420/T421 (AŞAMA 1 game-mode prep) keep runner busy
R98 T421: GN wrapper HW WSI needs DRI3/Present; our Xwayland has none -> D52 sw-WSI put_image (T423 PC proof, T424 wrapper check); T421 doc claim "sw WSI leaves Mali" unverified (coord thinks wrong) -> CONFIRMED wrong by T423 (sw WSI stays on GPU)

R99 implementers copy user-specific paths (game dirs, release names) into committed scripts/docs (T415/T425 Hades path) -> task text must reference env vars from orch/local/env, never literals

R100 phone tasks that exec via `adb shell run-as` run in runas_app (denies execmod), NOT app's untrusted_app_27 -> W^X/exec results invalid (T409 burned 9); use debug WineLauncherActivity (T435)

R97 accept scripts that call helper scripts running gradle are not detected as gradle resource -> parallel gradle/edit races (T435 vs T437); implementers bypassed stale-JNI guard with -x checkLodosWlFresh (removed; reviewers reject)

R98 GameNative is GPL-3 but ships PROPRIETARY parts (libredirect LD_PRELOADed into wine, steambootstrap, kgslshim, launcher host tzst) -> never vendor/bundle; T439 accept rejects them in APK/git; gaps listed in patches/gamenative/README.md
R101 vendor-closure w/o cut prefixes drags whole app (Steam/javasteam fork jar not on Maven) -> closures need explicit cut list; accepts must print error count, not tail (T439 a6-a10)
R102 half-vendored module wired into :app breaks every gradle task (T438 a5) -> vendor modules stay unlinked from :app until they compile

R100 clippy: native/lodos-wl has 18 warnings incl. dead ShmCopy* (live SHM path code, T394/T395) -> do NOT auto-clean until those settle; T516 excludes it
R103 12-10 release asset name: release.yml uploads LodOS-<ver>-arm64.apk; site/README expect LodOS.apk under releases/latest (T629)
R105 12-11 emulator app rootfs left at files/rootfs.off (T620 a2) because x86_64 desktop route SIGSEGVs on emulator -> emu smoke passes only w/o guest; restore: run-as org.lodos.app mv files/rootfs.off files/rootfs
R104 12-11 implementers edit files outside task scope (T630 Flathub changed CommandLineQuoter -> 2 stale tests broke T620 gradle accept) -> accepts with full testDebugUnitTest fail on others' breakage; REVIEW names owner task
## PHASES
P0 spikes: S1 mali bridge vkcube+zink glxgears | S2 wayland host+nested phoc+zero-copy | S3 phosh/gnome48 w/ elogind+mini-init (+test systemd --user standalone) | S4 box64+wine arm64ec in proot, Hades
P1 phone MVP apk (wizard, rootfs dl, start, audio, input, /sdcard)
P2 compat (box64/fex/wine, smart launcher, own pkg repo)
P3 game mode
P4 tablet (turnip, gnome, dex)
P5 generalize + github + CI

## TASKS (queue) [ ]=todo [~]=doing [x]=done
[x] T576 HEAD build fix: restore 101 files deleted by 51a2a108 (codex, gradle, deps none) -> unblocks Steam phone tasks
[x] T657 GÜVENLİK: mikrofon sürekli açık — sadece bir Linux uygulaması gerçekten kayıt yaparken aç; LodOS Ayarlar + ilk kurulumda 'Mikrofon' seçeneği (varsayılan kapalı)
[ ] T572 Steam login/profile+logout (user bug) requeued deps T576 (impl haiku, user 12-10 PRIORITY); T469 deps T460,T576 max14; T483/T500/T506 requeued deps T576
[ ] T597 android JVM unit tests green after T576 restore (codex, gradle, no phone); gates T469/T506/T572 (deps +T597)
[ ] T600 shellcheck -S warning clean: 13 scripts/tools files (free, PC, local)
[ ] T601 guest/sudo/sudo unit tests (free, PC, local)
[ ] T602 lodos-audio-relay main.rs +3 unit tests (free, PC, local)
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
[x] T316 a12 (0006 sw-sync-less fd; GPU 18 vs SW 14) T323 T384 T386  [x] T385 superseded by T316  [ ] T313 reopened (own phoc session)  [ ] T388 lodos-wl damage-only copy (PC)  [~] T365  [ ] T382 T387
[x] T388 damage-row copy 44us vs 4562 full [x] T365 phone tawcroot 35-55% faster | [!] T389 blocked 5x -> split: [ ] T390 PHONE app glmark2 SIGSEGV+bundled driver (agy) [ ] T391 PHONE app phoc 0003 AHB dmabuf>0 shm=0 (codex, deps T390) [ ] T387 FPS limiter (deps T316 only, max6) [ ] T392 PC gles2 dmabuf pacing A/B (pcdisplay agy) [ ] T393 APP fast-runner tawcroot setting (gradle codex) [ ] T389 integration (deps T391,T387)
[x] T393 tawcroot setting (code in T392 a1 commit, R67) [P] T392 parked (zero-copy parked 12-03) | [!] T394 blocked 5x (cairo 7 FPS, ngl 1-2 FPS PanVK tiler OOM) -> [ ] T396 PHONE scroll stage profile+A/B (codex) [ ] T394 reset deps T396 [ ] T395 deps cleared (keeper fix) [ ] T397 RESEARCH PanVK tiler heap OOM (PC agy)
[x] T395 black=keeper overlay fixed [x] T396 BOTTLENECK pacing (client 41ms, copy 11ms) [x] T397 tiler OOM=missing csf-v11/043 [x] T398 0007 tiler heap renewal [x] T399 zc 2-in-flight | [!] T394 22-26 FPS -> [ ] T401 lodos-wl async SHM copy + frame-done at vsync (PC codex) [ ] T394 deps T401 [ ] T390 deps T394 dropped (phone) [ ] T402 SPIKE PC GNOME 49+ proot+shim (codex) [~] T400
[x] T399 T400 (0003 EGL fence fd presents, PC llvmpipe; phone unmeasured) | [!] T401 reopened (hollow: tests std threads, copy still sync in commit) max6 [!] T402 reopened (dpkg chown EINVAL, no GNOME run) max5 | [ ] T403 Flatpak spawner PoC vendor DroidDeck (PC, agy) | phone: T394 (deps T401) T390 wait phone

[x] T402 GNOME 51 sid headless STARTS (elogind; _loginUser null, shim unexercised, PNG diagnostic only) [x] T403 Flatpak spawner PoC (no real flatpak run) | [!] T401 hollow 3rd time (test-local ShmCopyWorker, commit still sync) -> todo max8 w/ code recipe + stricter accept | [ ] T404 PC gnome-session+systemd1 log+real screenshot (codex) [ ] T405 RESEARCH GNOME51 display into our host (agy) [ ] T406 real flatpak run via spawner (agy) | phone: T394 (deps T401) T390 wait phone
[x] T401 a7 real async (lib.rs:1354) [x] T405 GNOME51 display=headless ScreenCast+PipeWire [x] T406 flatpak real run 343ms (ro-bind writable) [x] T390 bundled PanVK 294 FPS [x] T407 GameNative fetch (box64 bionic-only) [x] T408 games/play flavors (coord fixed accept) [x] T411 gamepad overlay | [!] T391 HOLD (game first) [!] T404 no real screenshot, parked until game demo done (use T405 ScreenCast path) [U] T394 HOLD | [ ] T412 glibc Box64 deb (PC codex) [ ] T409 PHONE wine (deps T412) [ ] T410 PHONE Hades (deps T409)
[x] T412 glibc box64 | [!] T404 blocked 4x (0-byte shot) -> todo a0 max3 agy, hint --headless --virtual-monitor | [P] T391 status user (game hold) | [ ] T414 RESEARCH game launcher (agy PC) [ ] T415 gamemode setup script (codex PC, deps T414) | T413 deps +T414,T415

[x] T414 T415 T416 (launcher research, gamemode script, one app targetSdk 28) | [!] T391 blocked 4x (AHB-only OK; glmark2 zink no swapchain -> no commits; shm client -> SHM) -> rewritten: simple-shm windowed, >=300 AHB, direct-scanout hint | [ ] T419 PHONE app glmark2 real swapchain (codex, deps T391) | T389 deps +T419 | AŞAMA1 only, no other queue (user)

[!] T409 a1 (game-mode rewrite) lost to phone off adb (no WINE_VER/PNG) -> stays todo 1/6 | [ ] T420 PC game-mode Xwayland rootful on lodos-wl PNG (pcdisplay agy) [ ] T421 RESEARCH GameNative Vulkan wrapper X11 WSI/DRI3 (PC agy) | T410 deps +T421
[x] T420 PC game-mode Xwayland(:77, host owns :1) on headless lodos-wl PNG ok; input unverified | [x] T421 VERDICT blocker NEEDS_DRI3 | [ ] T422 RESEARCH GN X server DRI3/Present reuse (PC agy) -> T410 deps +T422
[x] T422 PICK=C (wrapper readback; GN X server = Java DRI3 AHB modifier 1255, not reusable standalone) | [ ] T423 PC sw-WSI vkcube on no-DRI3/no-MIT-SHM X :77 real GPU (pcdisplay agy) [ ] T424 RESEARCH GN wrapper honors MESA_VK_WSI_DEBUG=sw + Mali linear hostvis (PC agy) | T410 deps +T423,T424 + REVIEW path C | T409 phone todo
[x] T423 sw-WSI on :77 no DRI3/MIT-SHM, Arc 1716 FPS, RENDERS_ON_GPU=yes  [x] T424 GN wrapper honors sw, Mali linear hostvis  | [ ] T425 phone-wine path C wiring + scripts/hades.sh (PC edit, agy) [ ] T426 RESEARCH HUD for bionic wine (PC agy) | T410 deps +T425,T426 | T409 waits phone

[x] T425 path C wiring (phone-wine.sh --exe, hades.sh; coord moved Hades path to orch/local/env HADES_EXE) [x] T426 HUD = Android-side view (GN PerformanceHudView ref), no MangoHud | [ ] T427 APP HUD overlay (gradle codex) [ ] T428 display-host presented-frame JNI counter (PC codex) | T410 deps +T427,T428 | T409 waits phone (offline)
[x] T427 HUD overlay (FPS stub -1) [x] T428 presentedFrames JNI counter | [ ] T429 wire HUD FPS->presentedFrames + hades.sh --ez hud (gradle codex) | T410 deps +T429 | phone offline: T409 waits

[x] T429 HUD FPS->presentedFrames + hades.sh LODOS_HUD=1 | [ ] T430 PC phone-wine.sh --stage-only dry run (kernel32/NEEDED libs, codex) | T409 deps +T430 max8 | phone offline; AŞAMA1 freeze -> only 1 PC task queued (no out-of-stage filler)
[x] T430 stage-only PASS (kernel32 from Proton x86_64-windows, MISSING_LIBS=0) | T409 runnable (phone offline) | no PC filler: staged box64 bionic, no qemu -> PC runtime smoke impossible

[x] T431 install-once overlay [x] T432 jniLibs freshness [x] T433 startup ok (stale JNI was cause; 2.1s first present) [x] T434 GN wine src: no Android exec path | [!] T409 9x ntdll exec-prot -> cause = run-as domain (runas_app denies execmod, T279) -> [ ] T435 PHONE debug app-process exec wxtest/wine untrusted_app vs runas (codex) | T409 todo deps +T435 max12
[!] T439 blocked a10 (closure pulled Steam/html5/download trees, javasteam KeyValue) -> todo max12 + REVIEW cut-prefix recipe + accept KT_ERRORS summary | [ ] T441 RESEARCH GN launch chain map for T440 (PC agy) | T440 model neon
[x] T441 GN launch chain doc | [!] T439 a12 hollow KT_ERRORS=0 (javasteam SNAPSHOT unresolvable; closure exempted SteamApp.kt which imports dragonbra) -> coord removed javasteam dep, todo max14 + REVIEW cut SteamApp | [ ] T442 RESEARCH+FETCH GN imagefs archive (PC agy) | T440 deps T439 (+imagefs per T442)
[x] T442 imagefs_bionic.txz fetched (no wine inside) | [!] T439 a14 closure 1277 errs -> abandoned closure; todo max16 DEPTH-0 recipe (stub only 31 imports com.winlator uses); coord disabled :app->:winlator dep (was breaking :app) | [!] T438 a5 failed on that build break -> todo max7 + diag REVIEW | [ ] T443 RESEARCH+FETCH GN default Proton wcp (PC agy, feeds T440)
[x] T444-T448,T450-T454,T459-T460,T466-T468,T471,T473 | [ ] T469 phone Steam load (haiku) -> T470 security (deps T469) -> T472 stability (deps T470,T475) | [ ] T474 screencap heads-up guard (deps T469) | [x] T475 HttpRootfsRepo atomic+.part (gradle, needs_phone=no) | [ ] T476 O-7 steam/gog asset licenses (PC, needs_phone=no) | [ ] T477 selftest+ime warnings (PC, needs_phone=no) | [U] T464 (deps T460,T469) -> T449,T455-T458,T461-T463,T465 | [!] T389 parked (scroll 47 OK)

[ ] T510 vk-bridge gen.py test_gen.py self-check (PC, free) | [ ] T511 docs/patches broken md links fixed (PC, free) | [ ] T514 RESEARCH tawc Epiphany NO_WINDOW reuse scan (agy, net) -> then requeue T368 | T368/T369 blocked w/ REVIEW (no blind retry)
[ ] T515 tawc doc 2 kırık link (free, PC) | [ ] T516 lodos-init+unix2abstract clippy -D warnings (free, PC) | [ ] T517 license-audit.py unittest | [ ] T518 pe-chpe.py unittest | [ ] T519 vk-gap.py unittest (all free PC, local:yes; keeps qwen busy)
[ ] T520 steam-closure.py unittest (PC, free; reopened max5: accept line5 `PASS`->`echo PASS`) | [x] T521 vendor-closure unittest | [x] T522 strace-gaps unittest | [x] T523 lodos-audio+relay clippy | [x] T524 lodos-rootfs+wine-launcher clippy (no-op, already clean)
[ ] T528-T537 unittest: check-patch-docs, check-strings, make-driver-index, ppm2png, embed_spv, bwrap-spawner, gamecenter schema/store/covers/bridge | [ ] T538 lodos-wl clippy -D warnings (all PC, free, local:yes; keeps qwen busy till phone ~19:00)
[ ] T539-T544 native crate +tests (audio, rootfs, wine-launcher, audio-relay, init x2) | [ ] T545-T552 native crate README.md x8 | [ ] T553-T561 scripts/*.sh header comment (purpose/Usage/Needs) 9 batches; all PC free local:yes, no gradle
[ ] T563-T564 lodos-init/lodos-ime +tests | [ ] T565 rpcgen.py unittest | [ ] T566-T570 .sh header comments (5 batches); PC free local:yes (user late, keep qwen busy)
[x] T571 lodos-wl: replace T538 allow(dead_code) x16 with cfg(test)/removal (free, local)
[ ] T579-T593 README x15 (native: elogind-shim, flatpak-bwrap, t385bt, vk-bridge, wlr-ahb, wxtest; tools: ahbprobe, colortest, flatpak-bwrap-shim, glesprobe, proot-bench, segv-bt, turnipprobe, vklayer-smoke, vkprobe) | [ ] T594 embed.py test | [ ] T595 gamecenter app.py test | [ ] T596 lodos-ime im.rs tests; PC free local:yes (user back 19:00)
[ ] T525 tools/wlctl.py unittest w/ fake socket (PC, free) | [ ] T526 check-arch-paths.py + fix docs/ARCHITECTURE.md stale paths (PC, free) | [ ] T527 check-patches.sh fixture tests (PC, free)

[ ] T562 PHONE T389 diagnosis: per-stage frame ms during app scroll (phone, agy) -> T389 deps; no fix yet
[ ] T389 requeued (status todo, max 8) after T562 VERDICT; REUSE line added
[P] T409 T368 T369 T166 T091 T093 T116 parked/superseded (status hold, REVIEW 12-09)
[~] haiku->codex for 17 todo Android/Kotlin tasks (user: Claude last)
[ ] T573-T575 queued (PC-only free, local): cargo fmt --check fixes lodos-init/rootfs/wine-launcher, ime/audio-relay, lodos-wl (T575 deps T571)
[~] T572 (user bug, Steam login) impl haiku->codex: HAIKU_OFF active

[x] T621 release prep (haiku a1: VERSION 0.1.0-pre-alpha, CHANGELOG, notes, site/README download) | [ ] T629 fix download 404: release.yml +LodOS.apk asset, site FAQ/roadmap (free, local, prio 12) | T489 REVIEW flaky lodos-init test, accept shows output

[x] T622 rootfs archive, T628 CI, T603 Steam logout/FH4, T630 Flathub, T489, T491, T613 (12-11 accept PASS) | [ ] T620 a1 fail (pre-existing quoter tests) -> deps T487 (quoter test fix, running a2)
[x] T614-T617,T624,T625,T487,T490,T492,T620 (12-11 accept PASS) | [ ] T633-T638 queued (PC local free, prio 70): +2 unit tests wine-launcher/ime text+proto/init graph+log/rootfs | T623 prio 30
[x] T633-T638,T623,T632,T610,T469 (12-11 accept PASS) | [ ] T639 RESEARCH Steam QR CM 60s drop (agy, prio 18) T640 locales rebrand T641 THIRD_PARTY licenses (free local, prio 30/32) T642-T643 +2 tests audio-relay/wine-launcher (free local 70) T644 RESEARCH video R/B swap (agy 50) | T504 impl haiku->codex
[x] T639-T644,T478,T597,T618,T627 (12-11 accept PASS) | [ ] T645 Steam QR keep authSession (codex emu, prio 16, user bug) T646 R/B per-AHB format + rebuild renderer .so (codex, 26) T647 phone verify (agy, 27, deps T646) | T648-T651 PC local free (shellcheck, rootfs tests, MangoHudConfigTest, check-site.sh)

## OPEN (need user)
- 2026-12-22 RULE (review pasted by USER): no new features until release blockers 1-6 are done. Nothing is DONE before it works from a CLEAN install AND on a second device. ORDER: (1) clean install on phone or tablet (needs USER: is the tablet's LodOS data disposable?) (2) DONE on phone 12-22: /opt/mesa-lodos is in the APK (scripts/build-mesa-lodos-glibc.sh) (3) phoc disconnect trigger, scroll 46-52 fps (phone) (4) release.yml does not build PanVK/wlroots/systemd shim: stops at check-release-apk.sh, build locally or add jobs (5) publish APK + both rootfs archives in ONE release (USER OK) (6) desktop audit gaps. PARKED: controls editor = branch wip/t504-controls-editor.
- 2026-12-22 USER DECIDES: desktop packages by apt on the phone (now) or prebuilt inside the rootfs archive (coord recommends prebuilt). Numbers in LOG 12-22 16:15.
- 2026-12-22 USER DECIDES: remove orch/ (1376 files) and the sponsor notes (docs/funding, ai.md) from the public repo? They stay in git history unless it is rewritten.
- 2026-12-10 RELEASE: site/README link releases/latest/download/LodOS.apk -> GitHub 'latest' skips drafts+prereleases: publish 0.1.0-pre-alpha as normal (non-prerelease) release, or link breaks. Asset copy fixed by T629.
- 2026-12-09 USER REPORT: current build: NO Steam game runs, only Hades works. User installing Forza Horizon 4 (Steam, DX12-only) to test this evening. Evening: phone T469 Steam-launch debug first; FH4 needs DX12 (vkd3d-proton on PanVK not proven yet).
- 2026-12-09 USER REPORT 2: Steam login/profile not shown on first open + frequent logouts (user was on Steam-blocked school net) -> T572 (haiku, phone). FH4 download failed (school blocks Steam).
- 2026-12-09 USER GAME PLAN: (1) make Alien: Isolation, Dont Starve Together, Blasphemous run reliably (T469 first) -> (2) DX12 test = Forza Horizon 4 (vkd3d-proton; also tests in-game auto hardware detection + Xbox/MS services). Expectation ref: GTX1060 3GB PC runs FH4 lowest 1080p ~80fps; user hopes phone gets close. RULE: game names are only TEST CASES picked by user - every fix must be GENERIC (all games), never per-game hacks. [CHANGED 2026-12-23 by user: generic fixes still come first; a small per-game SETTINGS table is allowed (GameFixes.kt), every row with source + reason, no byte patches, no changes to game files.]
- 2026-12-09 USER TARGET: run most of user library; success bar = FH4 720p low ~60fps (similar bar for other games, not GTX1060 parity). LATER (parked, after DX12): anti-cheat games (Apex, Overwatch) - research first; ban risk: user main Steam acct already has a VAC ban -> NEVER test anti-cheat on main acct; use a separate free Steam acct + F2P games whose devs enabled Proton EAC/BattlEye (areweanticheatyet.com); research task first. User-OK exception: Payday 2 on main acct (user accepts ban risk) as 1st anti-cheat case; research must first verify which anti-cheat PD2 really uses (may not be EAC/BattlEye -> not a real EAC test).
- 2026-12-08 USER FAR-FUTURE GOAL (parked, do NOT queue yet): Elden Ring (DX12, user-owned) with performance mods + FSR (OptiScaler-style upscaler/FG) as a showcase. Prereqs in order: Alien: Isolation (DX11) solid on phone -> one DX12 game via vkd3d-proton on PanVK proves DX12 -> lodos-fg/FSR work -> then Elden Ring offline (launch eldenring.exe directly, no EAC).
- 2026-12-07 USER: T460 Steam login on phone (LodOS > Steam > QR or user/pass tab), then Game Center > Steam > Kur Blasphemous; then tell coord -> T460 todo. ALL queued tasks (T449,455-458,461-465) depend on T460/T464 => runner idle until then.
- 2026-12-06 01:40 NOW: PAUSE+AGY_OFF removed (agy quota renewed); codex acct2 still out till 2027-01-02. Phone must be plugged (all todo needs_phone). Next: T410 Hades 1280x720 >=60fps via vendored Winlator (T440 done: winecfg on phone), then T436 virtual gamepad (GameNative inputcontrols), T438 Krita reopen. D52 = vendor GameNative code, never reimplement.
- 2026-12-03 PRIVACY before next push: 109 unpushed commits contain your personal Hades path/release folder name (scripts, docs, ai.md); now moved to orch/local/env. Want history squashed/filtered before push? (coord will not push without OK)
- 2026-12-03 PLAN (USER, SOURCE OF TRUTH): docs/plan/lodosplan.md. targetSdk 28 (no Play). ONAY KURALI: no stage/step is done until USER verified on the real phone (PC/accept PASS = only 'ready to try'); gates T417 (A1 FPS) and T418 (A1 kabul) are status user, coord sets done only on user word. FROZEN: GNOME 51, Flatpak, everything outside AŞAMA 1 (parked). AŞAMA 1 chain (phone, serial): T391 -> T389 (>=60 FPS scroll) -> T417 user -> T409 (GameNative wine/box64 + vk-bridge) -> T410 (scripts/hades.sh: Hades+MangoHud on phoc) -> T418 user. AŞAMA 2 (GameCenter in Linux, per-game profiles, virtual buttons) LOCKED until T418 done. Reviewer: do NOT queue anything outside the active stage.
- 2026-12-03 USER GOAL (supersedes 12-02 order): phone = laptop-class Linux PC experience. Input = TOUCH + on-screen keyboard (not mouse/kb). Order: 1) smooth + never-black app desktop TODAY (T394,T395; SHM copy path, zero-copy parked) 2) GNOME apps open fast (tawcroot default flip after full-session phone test, D44) 3) latest GNOME (49+/50) session replacing phosh if systemd shim hybrid (T276 verdict shim) works on phone; phosh stays fallback 4) Flatpak on phone (T274 FLATPAK_BWRAP shim) 5) Wine/Windows apps (GPU = vk-bridge system driver, D48): unpark T196 with patches/wine 0001 (T290) + box64, then T313 parity vs Winlator; goal >= Winlator FPS on own PanVK stack + lodos-fg (FSR1/FG). Reviewer: queue in this order, max 1-2 steps ahead; implementer codex; Claude coordinator only, minimal.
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
- 12-22 clean install, second round: PC'DE GEÇTİ, TABLETTE DENENMEDİ (passed on PC x86_64; not run on tablet or phone). (1) SHUTDOWN BUG in the app: SIGTERM reaches lodos-init under tawcroot (clean stop 3.1 s) but proot ignores it, and SIGKILL of proot left 3 guest processes running -> session/GuestTree: SIGTERM only to lodos-init, which stops its services; SIGKILL after stopTimeoutMs only to what is left (unit tests with a proot-like process; not run on Android). Setup commands (apt) get SIGTERM as a whole tree, retry runs dpkg --configure -a. (2) init.log vanished because the test's cleanup failed and the rootfs was deleted under it; lodos-init now recreates a deleted log, bug report now includes init.log (it never did), device scripts rename instead of delete. (3) squeekboard was fine: the test skipped the app's session script; it now uses it. (4) every wait in the test has a limit, prints logs, fails (checked with a removed unit). (5) test takes a screenshot, taps the top bar (scripts/wl-click.py) and checks that the panel opens. (6) USER: top bar shows no date/clock/battery, still opens quick settings (PhoshTopBar, gtk.css); phosh still reserves its height; battery tile in the panel stays. (7) install: 127 s of steps on PC, downloads 139 MB rootfs archive + 252 MB packages (107+116+29) = 391 MB, 1488 MB installed; USER decides on a prebuilt rootfs. (8) stray image file "info:" removed from git.
- 12-22 runner of the 12-20/21 fps + freeze numbers: phone-ui-fps, phone-app-scroll, phone-gc-open-loop and the app session = tawcroot, no repeat needed. proot: glmark load in phone-gpu-safety, helper commands of phone-gamecenter-test. Not recorded: ad-hoc glmark2/vkcube runs of 12-20 (T681).
- 12-22 external review of the project checked claim by claim. FIRST INSTALL WAS BROKEN: compositor, shell, lodos-init and units were installed only by the debug ProbeActivity over adb; the release rootfs is a bare Debian (182 pkgs) and the wizard never added them. Fixed: session/DesktopProvisioner (setup, desktop, apps, services, defaults + runtime; repairs a half install; progress from apt; stop kills it), scripts moved to DesktopPackages.kt. scripts/pc-clean-install-test.sh = release archive -> app extractor -> app scripts in proot -> init+phoc+phosh stable: CLEAN_INSTALL_OK on PC (x86_64). NOT run on Android yet. Also: license docs corrected (steam_api*.dll = gbe_fork LGPL-3.0 not Valve; unused GalaxyCommunication.exe removed; PanVK zenithblue notice; LICENSES/ in APK), home/ + .DS_Store removed, README/FAQ/site no longer claim a download/sub-second apps/no sign-in, CI: 27 missing checksums, conscrypt off in winlator tests, EN/TR strings; scripts/check-release-apk.sh gate in release.yml; phone scripts keep the log (logcat-rotate.sh) and the user's Game Center config.
- older entries: docs/ai-log-archive.md
- 12-21 00:00 coord: user OK to exceed 80% weekly. simpleperf works: `adb shell simpleperf record --app org.lodos.app -p <guest pid> -e cpu-clock` (run-as form fails). Nautilus scroll CPU: GTK+gobject+glib+libc ~72%, panvk+gallium(zink) ~24%; flat (no hotspot; stripped). Session apps inherit lodos-init cpuset top-app + CPUs 4-7; adb-launched bench apps don't (pin 4-7: Nautilus 46 -> 49-52 fps). wlroots 0007 caught 2nd host loss 23:43:04: errno=104 ECONNRESET (lodos-wl closed phoc), phoc exit 75 + auto-restart OK. lodos-wl now sets per-client max out buffer 1 MiB (was 4 KiB, wayland-backend feature libwayland_server_1_23, no new NEEDED). Could NOT reproduce kill by SIGSTOP phoc + touch flood (3 s and 15 s, old build survives; kernel sock buf 224 KB) -> real trigger still unknown; my `logcat -c` erased lodos-wl disconnect reason twice -> phone-ui-fps.sh uses logcat -T now. Next occurrence: read "client disconnected ... (reason)".
- 12-21 00:05 coord: phosh shell is smooth: app open (Console) 57-119 fps, idle after (no continuous redraw); "Show All Apps" is a 3-frame jump by phosh design (enable-animations=true). Remaining weak spot = in-app GTK4 scrolling 46-52 fps (GTK CPU-bound, flat profile). Note: device clock ~1 min behind PC; use device `date` for logcat -T.
- 12-21 00:08 coord: user "Game Center açınca kitlendi" 23:56:56: GC drew 120 fps on launch, user tapped a card at 23:57:02.9 (x940 y2000), then GC ~no frames for 20 s (44 frames 23:57:05-25), user pressed back 5x (lodos-wl slot=99 bottom swipe). Not reproduced (4 tries: launch via phosh, tap ARK -> page in <5 s). Each app launch gives 1-2 s of phoc 50 ms acquire-fence timeouts (launch hitch). Added GC main-loop hang watchdog: stall >2 s -> all thread stacks to ~/.cache/lodos-gamecenter/hang.log + stderr (init.log). Deployed to phone /opt/lodos-gamecenter. Also killed user's GC instance by mistake during A/B (pkill -f).
- 12-21 00:17 coord: user: Bazaar "network but viewing cached Flathub". Root cause: user flatpak repo missing an appstream object (REFRESH-WORKER-CRITICAL "Opening content object cb56375d... openat: No such file"); likely an interrupted transaction (22:20 failed GL checkout during my many session restarts). Fix on phone: `flatpak update --appstream --user flathub` -> Bazaar syncs, banner gone. Also: inside flatpak sandbox GIO picked GNetworkMonitorSystemd -> available=False; session env now exports GIO_USE_NETWORK_MONITOR=base (installed). Debug tip: `flatpak run --env=G_MESSAGES_DEBUG=all io.github.kolunmi.Bazaar`. TODO: self-heal appstream after interrupted transactions.
- 12-21 00:25 coord: user: "flatpak apps don't install". Root cause: flatpak wrapper (5d009f1a) exported fake DBUS_SYSTEM_BUS_ADDRESS -> install's parental-controls (malcontent) step failed "Could not connect". Real cause behind 5d009f1a: org.freedesktop.Accounts activation needs root (Spawn.PermissionsInvalid). Fix: GuestSessionService renames Accounts.service -> .lodos-disabled each session (bus answers ServiceUnknown, flatpak skips) and wrapper no longer fakes the bus. Verified on phone: install + run gnome Calculator via wrapper OK (then uninstalled).
- 12-21 00:45 coord: user: still can't install in Bazaar. c6ecad31 only fixed CLI; Bazaar uses its own bundled /app/bin/flatpak (FLATPAK_USER_DIR=~/.local/share/flatpak). Real Bazaar error: checkout of Platform.Locale commit ea45fef... "openat: No such file" = same corrupt commit left by the 22:20 interrupted transaction (my session restarts). Fix on phone: `flatpak repair --user` (dropped corrupt ref). Verified: Bazaar sandbox flatpak installs Calculator OK (then removed). TODO: auto `flatpak repair --user` when a transaction fails with missing objects.
- 12-21 00:50 coord: Bazaar installs still failed (new pull of Platform 26.08: "Opening content object ...: openat ENOENT", object present). Root cause: tawcroot resolved hardlink tokens only in RO binds (0010); Bazaar's sandbox binds ~/.local/share/flatpak RW -> ostree objects (token symlinks) unreadable. Fix: 0010 drops the read_only condition. Host tests 2808 pass / 1 known fail. Phone: Bazaar-bundled flatpak installs Platform 26.08 OK; Bazaar starts. Earlier "corrupt repo" diagnosis was wrong (same cause).
- 12-21 01:25 coord: Bazaar install still failed for extra-data apps (Geekbench7): (1) sandbox /usr = runtime, FLATPAK_BWRAP=/usr/local/bin/lodos-bwrap missing -> spawner sets FLATPAK_BWRAP=/etc/lodos/lodos-bwrap (shim copy, guest /etc is shared); (2) nested request binds via Bazaar alias ~/.var/app/<id>/data/flatpak (guest symlink) -> tawcroot "bind add failed" -> GuestHostMap.resolveLinks; (3) /app/extra forced ro -> honor op ro=false under /usr,/app (kept as real bind). Unit tests pass. Phone: Bazaar-bundled flatpak installs Geekbench7, it runs; Bazaar starts.
- 12-21 01:40 coord: user: installed flatpak apps missing from grid / don't open. (1) Bazaar's bundled flatpak exported Exec=/app/bin/flatpak (absent outside sandbox -> GIO hides) -> session env FLATPAK_BINARY=/usr/bin/flatpak + session-start rewrite of existing exports. Grid now shows Geekbench/Heroic/Zen. (2) tawcroot followed absolute symlinks inside ro binds on the host (zypak-wrapper, X11/xkb) -> 0010: restart translation from guest root (ro binds only; /proc magic links are host paths). Heroic now starts (process up) but NO window yet; Zen starts children then exits (no xkb error now). TODO: Heroic window (electron: drm render node EACCES), Zen exit.
- 12-21 18:45 coord: user: stop per-app fixing, want normal desktop Linux. New tools: scripts/phone-desktop-audit.sh (CAP lines, guest + flatpak sandbox; ok=15 missing=26 broken=10) and scripts/phone-app-matrix.sh (launch every launcher app in the RUNNING session like phosh; 20 OK / 4 fail / 2 terminal). Gap classes: (1) GPU for non-GTK toolkits: Heroic/Electron no window (no /dev/dri/renderD128), Krita SIGSEGV (Qt xcb GL), FilmCraft wgpu "vulkan found no adapters"; (2) audio: no pulse/pipewire in session, relay not in rootfs (only T087 test path); (3) portals/keyring/upower missing (Debian pkgs available: xdg-desktop-portal-phosh/-gtk, gnome-keyring, upower); (4) LANG=C.UTF-8 though Android tr-TR and tr_TR.utf8 exists; (5) Steam shortcut lodos-game-214490 Exec lacks --exe. Zen now opens (after tawcroot abs-symlink fix).
- 12-21 19:20 GPU class (flatpak): spawner puts flatpak's GL-extension --dir/--symlink ops (egl_vendor.d, icd.d) in per-sandbox overlay bind (files/flatpak-overlay/<hash>), applies guest GPU plan (panvk bind+VK_ICD) + libdisplay-info copy, LD_LIBRARY_PATH = app + ld.so.conf dirs + panvk, drops guest LIBGL_DRIVERS_PATH, ZYPAK_ZYGOTE_STRATEGY_SPAWN=0; rw-bind relative links escaping bind (xdg-run app -> ../../flatpak/app) rehomed to host path (flatpak prints F: warnings, harmless). Result: flatpak EGL = zink/PanVK, Heroic opens. Session: unset EGL_PLATFORM for apps (X11 EGL SIGSEGV); LANG tr_TR fixed (locale-archive is tawcroot token). Matrix 21 ok/3 fail.
- 12-22 coord (PC only, phone off; NOTHING below ran on the phone yet): (1) Steam desktop shortcuts: lodos-launch-game resolves the exe from the host Steam list by appid. (2) scripts/guest/lodos-session-services + SessionServices.kt: phosh is exec'd without gnome-session/systemd --user, so sound, gnome-keyring, portals and XDG autostart never ran (lodos-clip neither) -> started from mobileShellScript; needed Debian pkgs installed in background, effective next session. Portal deadlock 25 s (gtk backend asks the Settings portal, portal waits for backend) -> portal D-Bus activation disabled, backend first. (3) tawcroot 0012: /proc/<other pid>/root = guest root (portal refused every caller). Host tests 2809 pass / 1 known fail. (4) audio relay: poll() when idle (was ~500 wakeups/s), no cut PCM chunks. (5) PC was reinstalled: default JDK 27 breaks gradle 8.11 -> orch/env.sh picks JDK 17; ~/.cache/bin and ~/.android/avd gone; 5 missing dependency checksums added (compared with Maven Central). T650 done. Tests: gradle 595 pass, APK builds; scripts/pc-session-services-test.sh PASS; pc-audio-test OK.
- NEXT phone: check sound, portals (file chooser, dark mode), keyring, autostart/clipboard, Steam shortcut, background pkg install; rerun phone-desktop-audit.sh + phone-app-matrix.sh. Then X11 GPU apps under Xwayland (no DRI3: Krita, FilmCraft); Chromium no render node -> sw; upower.
- 12-22 16:15 coord (PC only): install method measured, new scripts/pc-install-netloss-test.sh (+lib/cut-proxy.py). NOW: 139 MB archive + 252 MB packages = 391 MB, steps 127 s on PC. PREBUILT (x86_64, without apt lists/cache): 499 MB gzip-6, 349 MB zstd-19, unpacks in 3 s on PC; app extractor reads .tar.zst; archive download already resumes (HttpRootfsRepo). NETWORK LOSS in apt steps: refused connections -> required step fails only after 167 s; silent stall -> no failure within 240 s (progress frozen); rerun with network completes and keeps the 20 MB. BUG (open): 'apps' step is optional and nothing in a release build runs it again -> loss there = install reported OK but no squeekboard/nautilus/settings forever. BUG risk (read in code, not run): retired-apps installScript and session-services install start at the same time in the background, only the latter has DPkg::Lock::Timeout. Prebuilt removes both; if apt stays: retry apps at session start, one install queue, stall watchdog. Not measured: arm64, phone time.
- 12-22 17:00 coord, PHONE, CLEAN INSTALL (user OK to remove the app; debug key was lost with the PC reinstall, so update was impossible; Demo + game list saved in ~/backups/lodos-phone-20261222; Steam/Hades/flatpak data gone). apt path works end to end: 11.5 min from Start to desktop (desktop pkgs 3.6 min, apps 6.3 min). Bugs that only a clean install shows, all fixed + verified on the phone unless noted: (1) lodos-wl SIGSEGV at first Start, NULL xkb context when /usr/share/X11/xkb is missing. (2) GTK windows empty: patched Mesa was never shipped -> scripts/build-mesa-lodos-glibc.sh (PC cross, 2.5 min), assets/mesa-lodos -> /opt/mesa-lodos. (3) app updates never replaced lodos-init/units in the rootfs -> DesktopProvisioner.refreshRuntime. (4) sound/helper processes survived session stop -> lodos-init end_descendants; stop 3-4 s, 0 left. (5) 20 s useless wait before the overlay goes. (6) xwayland package missing (X11 apps) -> added; NOT yet tried on phone. (7) Android 16 KB page warning: stale liblodos_wine_launcher.so rebuilt + check in check-release-apk.sh. Top bar hidden, pull-down panel opens; audit ok=12 missing=9 broken=5 (sound, portals, keyring, notifications OK).
- NOTE staging: gradle does not pick up build/init or build/rs: run scripts/stage-jnilibs.sh first. Do not mix Mesa: a client with mesa-lodos crashed a phoc still running on Debian's Mesa (SIGSEGV, logs build/crash-1652).
- Debug builds: files/rootfs-manifest.json overrides the packaged manifest (http://127.0.0.1 allowed; adb reverse). -Plodos.idSuffix=.test = side-by-side build (built only, never run).
- 12-22 17:10 coord, PHONE: phoc SIGSEGV of 16:52 (build/crash-1652) = mixed Mesa ACCEPTED by the user's criterion: fresh session with mesa-lodos in phoc too, kgx opened/closed 20x, same phoc+phosh pid throughout, 20/20 windows seen (rounds 8 and 16 still in the opening animation at 3.5 s; slow opening, cause not looked at). Script + screenshots + logs: build/cycle20{.sh,/}. Not reproduced on purpose with a mixed session. **The ECONNRESET freeze (phoc loses lodos-wl) is NOT closed by this; it stays a separate open bug, save logs first when it recurs.**
- 12-22 black screen after a session stop (notification "Stop"): DisplayActivity stayed open, watchdog asked for a restart every 2 s but RESTART_COMPOSITOR ignores a stopped session. Fixed: the display closes and the LodOS menu comes back; desktop button starts a new session. Verified on phone in front; stop while LodOS is in the background uses the same check in onResume, not tried. From adb never send bare session.START while DisplayActivity is open (it deletes the live socket -> "display socket timeout"); open MainActivity instead.
- Prebuilt archives with xwayland: arm64 sha256 3d2ffa06.. 340599067 B, x86_64 b6b669cd.. 349462062 B (build/release, not published). NEXT: phone clean install with the arm64 one (needs a data reset, ask first).
- 12-22 18:00 coord, PHONE embedded archive (no wipe-risk data found first): network cut at 50% for 25 s -> .part kept, resumes at the same byte, desktop opens; needs a tap on "Yeniden Dene" (no automatic retry, raw English error). Timed at 1.0 MB/s (measured GitHub speed on the phone's Wi-Fi; served over USB with that limit): download 341 s + verify/unpack 5 s + first start 10 s = 5.9 min / 341 MB, vs apt path ~13.9 min / 377 MB (11.5 min measured without the 139 MB base download, that part is calculated). phoc/phosh/lodos-init exe = libtawcroot.so, tracer 0.
- Opening kgx 40x: no slow opening (0.35-0.45 s), phoc never crashed. Slow CLOSING 3 s in rounds 21,29 / 7,14: last GPU thread in kernel state D __flush_work (kbase teardown), window already gone; not a fixed 1-in-8.
- FIRST SESSION BUGS (every new user): setup's big Start button opened the green shmfill test (092b4d0e); START sent twice -> second one restarted the session and left sound, Game Center bridge and sudo bridge closed -> one start path + startBridges() after the restart.
- STORE: flatpak + Flathub remote in the archive, setup checkbox (default on), scripts/guest/lodos-store-install (libflatpak transaction, resumes; PC test: network cut + kill -9 -> completes, fsck clean), Android + desktop notification with percent, sandbox warning. 564 MB network, 1.7 GB disk (measured, language tr).
- HAND-COPIED, NEVER SHIPPED: files/gn (Wine): imagefs_bionic 184 MB, Proton arm64ec 100 MB, FEXCore, wrapper-gamenative, extra_libs; staged only by scripts/hades.sh & co. On a clean install no Windows/Steam game can start ("T440 Proton runtime is not staged"). Needs an installer + a decision where the files are hosted. lodos-pin-android was hand-copied too -> now in the APK. Release rootfs URL in the manifest is 404 (no release published).
- 12-22 19:15 coord: WINDOWS FILES now a download offered on demand (setup/GameFiles*, 123 MB, resume + sha; scripts/make-wine-runtime.py; docs/WINDOWS-GAMES-PACKAGE.md). User decided: Microsoft/Valve/unknown parts and video codecs stay out; sources (231 MB tar) go next to the package. NOTHING PUBLISHED. Phone: download + cut + resume + ColorTest picture OK; no real game tried.
- FREEZE of 18:24 = Android phantom-process limit (32 child processes, kills the OLDEST first = lodos-init, dbus -> whole session). NOT the ECONNRESET freeze: that night phoc stayed alive and logged errno 104 itself; the 24 kills of 12-22 gave no ECONNRESET; no system log of 12-20 is left. Keep them separate.
- 30-min test (phone, build 151a7732): desktop 20, +store 27, +terminal 29, +file manager 30, +Windows game 39 -> killed after 3 min; session restarted by itself (no freeze) but the open Linux apps were lost, the game lived. Only way to run all of them: the user's Android developer option "disable child process restrictions".
- KEYBOARD: setting said "Android keyboard" while its guest side was never started -> typed text went nowhere. Now KeyboardMode.active() = Linux keyboard unless the bridge is on; choice hidden.
- GAME END: GameActivity closes when the program ended (message if it never showed a picture).
- 12-22 19:40 coord, CHILD PROCESSES (limit 32, all apps together): idle desktop 17 -> 7 on phone (init, dbus, phoc, phosh, bash helper, squeekboard, pulseaudio). Sound player+relay = thread in the app; one dbus-daemon for both buses (needs a config with two <listen>: --address with a list opens only the FIRST, Bazaar then crashes with status 11); portals/keyring by D-Bus activation; clipboard fetched when LodOS leaves the front. Store+terminal+files+Windows game = 31, peak 33 (was 39): STILL AT THE LIMIT, the user's Android switch stays necessary. Warning at 28 seen on phone; guide (setup step 5/6, ProcessLimit.kt) unit-tested only, NOT seen on phone.
- Kill order (AOSP PhantomProcessList): owner app process with the worst oom_adj first, then OLDEST first. "Helpers first" would need them to be children of a second, less important app process (e.g. the flatpak spawner with its own android:process). Not built.
- GAME START SCREEN stayed 120 s for small windows (average brightness of the whole screen); now 1 % lit pixels -> winemine 5 s on phone.
- SOUND in-app: relay must check for a replaced FIFO on a timeout too (stale pipe of the last session = silence); fixed + test; AAudio player of the app seen on phone.
- NEXT: user's OK for the Android switch -> 30 min with 39+; then keyboard on phone; then clean install (look for saves first, ask).
- 12-22 20:35 coord, PERMISSIONS (user order): 12 -> 6 in the APK. Gone: MANAGE/READ/WRITE_EXTERNAL_STORAGE, REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, FOREGROUND_SERVICE_SPECIAL_USE + _DATA_SYNC (only enforced from targetSdk 34). Files: storage/HomeDocumentsProvider + ShareActivity; XDG folders moved from ~/Android/X to ~/X. MIC was never connected to the guest before: now pulse pipe-source + in-app reader (native capture::serve), opens only when a program records, silence without permission; PC test mic-idle/mic-record/mic-closed. ManifestExportTest pins the permission list.
- LATER, separate task, NOT started: raise targetSdk (needs the FGS type permissions back, Wine patch T290, a way to run programs from app data). A half-day trial on its own branch is ordered after the clean install.
- 12-22 20:52 coord, 30 MIN TEST on phone with the Android switch off (user's OK, build 27cb3628): 45-47 programs, see build/freeze30/out39.txt; setting put back to null afterwards.
- 12-22 21:10-21:55 coord, PHONE: 15 s key delay = phoc waits for an app's exported fence while the app's GPU group stays parked (missed wake-up). Fix on trial: panvk 0019 (app wakes itself), was 6/20 stalls, first version 0/20, final version under test. Facts and the user's test list: docs/research/keyboard-lag-15s.md; evidence ~/backups/lodos-lag-20261222. Inspector notes: build/MUFETTIS.md (read after every test and before new work), answers build/AJANDAN.md. Old-version measurement last; clean install after the keyboard tests and the 30 min test.
- 12-22 22:10-23:30 coord, PHONE: likely ROOT CAUSE of the 15 s freeze: each subqueue is its own CSG on kbase but signalled the others with CSG scope. panvk 0020 (SYSTEM scope), alone without 0019: 20 openings + 16 rounds with 4 apps = 0 stalls (before 6/20), phoc wait <0.55 s. 0019 stays as safety net. glmark2 0018 vs 0019 equal; games not measured. Lost letters while the page scrolls: wlroots dropped commits with an old serial; wlroots 0008: 2/150 lost -> 0/450. Earlier 'main' rounds of the measuring build were invalid (no gtk-launch on phone). Facts: docs/research/keyboard-lag-15s.md. NEXT: keyboard list, 30 min with the process limit ON.
- 12-23 00:20 coord, PHONE: Turkish keyboard default + black screen race fixed (d99551ab). Wine window keys OK by `input`; Tab was VK_OEM_8, fixed in winlator Keyboard.onVirtualKeyEvent (new unit test NOT run: robolectric & co. fail gradle dependency verification: junit-bom 5.8.2, guava-parent 33.3.1, coroutines-bom 1.6.4). PUSH of master approved but STOPPED: CI-like Android build fails on that; waits for user. OPEN: no soft keyboard in GameActivity; after an app update with the display open, the green test client starts. NEXT: editor under proot, 30 min with process limit ON.
- 12-23 00:40 coord: 30 MIN TEST WITH PROCESS LIMIT ON FAILED (phone): 4 apps + winemine = 35 > 32, init/dbus/phoc killed after 1.5 min, apps lost. User: known, does not block the push. Idea to plan (no code yet): close the desktop while a game is full screen, reopen after, no document lost. 3 pom sha256 verified against Maven Central and added. proot runner hides store apps (tawcroot link tokens).
- 12-23 01:3x coord, PHONE (target 28): game menu -> Keyboard opens the phone's keyboard over a Windows program (GameKeyboardView); all Turkish letters reach Wine (needed XLOCALEDIR for libX11 and text events instead of Alt+C). After an app update Android's bare restart of DisplayActivity now opens the desktop. Warning when 'fast way' is turned off (built, NOT seen on phone). git push = 403: the gh token has no write right. Rollback APK (28): build/lag/geri-donus-28.apk.
- 12-23 00:55 coord: trial/target-sdk-36 merged into LOCAL master (not pushed; before: 6f3d4e6a). PHONE runs target 36 (install -r, data kept): desktop, store apps, editor, keyboard, sound, Wine probe OK. Hades not on the phone -> menu and Tartarus measurement open. PUSH blocked by 403 (gh token without write right).
- 12-23 01:05 coord: pushed master 02598700 + trial/target-sdk-36 (user's OK). GitHub CI: self-test OK, Android build FAILED: missing fingerprints. CORRECTION: commit b8ca935c says the three poms were added, they were NOT (the script had stopped). Now really added + junit-bom-5.9.2.module; build with an EMPTY gradle home as in CI passes. NEXT: Heaven on the phone (build/heaven/start.sh), then Stardew.
- 12-23 01:25 coord, PHONE 36: Heaven crash fixed (WINEDLLOVERRIDES n,b for DXVK, 2a8d2cfd, local). Heaven 720p HIGH: ~15 fps, GPU bound; 13 freezes of 2.0 s = Mali driver GROUP_ERROR_FATAL (542 GPU faults in 550 s), shader compile only in loop 1. Details build/AJANDAN.md 14. GitHub CI of 2327e9f3 green. NEXT: Stardew; cause of the GPU faults.
- 12-23 01:46 coord: Steam login QR fixed (black/white, margin), user logged in with it on the phone. Password login: InvalidPassword, cause unknown; diagnosis build build/lag/sdk36-login.apk not installed yet. AJANDAN 15.
- 12-23 01:53 coord: Game Center showed 3-5 of 129 Steam games (stopped polling during sync): fixed; login warns over 64 characters; both committed, not on the phone yet. NEXT: install after the Stardew download, DXVK version experiment with Heaven (GPU faults), Stardew.
- 12-23 02:10 coord, PHONE: Heaven with DXVK async-1.10.3: 0 GPU faults, 0 two-second freezes (2.6.1-gplasync: 542 and 13), loop 2 worst 1% 6.6 fps (1.8), avg 16.2 (15.0). Default unchanged, per game choice exists. AJANDAN 17. NEXT: Stardew (downloaded).
- 12-23 02:35 coord, CORRECTION: 2.6.1 repeated gave 0 GPU faults, so 1.10.3 is NOT shown to fix them. 1.10.3: 640x360 50 fps, 720p 26 fps (45 s after loading). Shadow flicker reported by the user, not visible in stills; videos and A-B-A-B runs going on. AJANDAN 18.
- 12-23 03:03 coord, END OF DAY: A-B-A-B with a fresh LodOS: 2.6.1 268/297 GPU faults, 1.10.3 0/0; brightness jumps in videos of both. Runs started by am: ~15 fps, by the bridge: ~25 fps and no faults, so the two start paths may use different settings. NEXT: build/heaven/order.py on the two videos, then compare both start paths. AJANDAN 19-20. Default DXVK unchanged, nothing pushed.
- 12-23 12:06 coord, PHONE: removing LodOS from recents now ends session and sound; black screen on the next start fixed (reproduced, then 2/2 ok). Heaven videos: "going back" pictures are incompletely drawn ones (black or stone surfaces missing) in both DXVK versions, not a wrong order. AJANDAN 21-22. NEXT: note 16 item 2 (Game Center stuck), then a DXVK_ASYNC=0 video.
- 12-23 13:12 coord: missing surfaces in Heaven = tessellation on Mali, five settings do not fix it, closed as docs/BUG-mali-tessellation.md. Earlier am-started runs had wrong Heaven settings, so 2.6.1 vs 1.10.3 is still open. Took the Steam path fixes of agent 2 (a1cb6ef0, 79c7c1b4), tests ok, not on the phone yet (phone has the experiment build). AJANDAN 23-25. NEXT: install, then note 16 item 2 (Game Center/Stardew).
