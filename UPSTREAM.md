# Upstream contributions (tracker)

Fixes/features we made in third-party projects. Details per patch: patches/<project>/README.md.
Flow: agent writes the patch + README -> reviewer marks "upstreamable: yes" candidates here -> Claude prepares the branch/fork + PR text -> **the user approves each PR** -> `gh pr create` (account: user's gh login). Respect each project's CONTRIBUTING (DCO sign-off, CLA, issue-first, code style, tests).

| project | patch | summary | upstreamable | status | link |
|---|---|---|---|---|---|
| bionic-vulkan-wrapper | 0002-lodos-no-cutils-icd-exports | drop libcutils.so (non-NDK) dep + vk_icd-only export map | yes | issue opened 2026-11-27 | https://github.com/leegao/bionic-vulkan-wrapper/issues/231 |
| phosh | (report only; local workaround patches/wlroots/0002) | phosh 0.46 home layer-surface commits 0x0 size w/o opposing anchors -> wlroots 0.18 protocol error; check phosh main first, then issue | yes (phosh issue) | candidate | |
| mesa | 0001-egl-wayland-zink-kopper-without-render-node | honor LIBGL_KOPPER_DRI2 in Wayland EGL without a DRM render node | yes | candidate | — |
| wlroots | 0001-lodos-nodrm-gles2-shm-readback | GLES2 surfaceless EGL with SHM render-target readback for no-DRM nested Wayland | yes | candidate | — |
| wlroots | 0004-lodos-nodrm-linux-dmabuf-v3 | linux-dmabuf v3 global without DRM main device (no feedback) for no-DRM compositors so GPU clients present dma-bufs | maybe (needs proper no-device API instead of env switch) | candidate | — |
| mesa (turnip) | mesa-turnip/0001-export-android-icd-symbols | export vk_icd* entry points in Android version script so Turnip loads as standalone ICD | maybe (check upstream android build intent) | candidate | — |
| tawc (tawcroot) | tawc/0001-tawcroot-chdir-to-rootfs-when-cwd-outside-view-main (rebased on main c031f3d) | move launcher cwd into guest root when inherited cwd is outside the rootfs (fixes getcwd ENOENT in guest shells); bug still present on main 2026-12-01 | yes | draft ready (docs/upstream/tawc-issue.md, not posted) | https://github.com/wmww/tawc |
| wine (hangover) | 0001-android-anon-copy-image-sections | anonymous RWX fallback for executable sections when file-backed PROT_EXEC mmaps fail with EACCES on Android with execmod | no (LOCAL-ONLY, Android-specific) | local | third_party/src/hangover |
| panvk-kbase | (none; kbase series applied at build time, not tracked) | glibc PanVK kbase build for Mali-G720; kbase source has no upstream LICENSE | no (LOCAL-ONLY, license unknown) | n/a | — |
| systemd-user-shim | 0001-dbus-add-StartTransientUnit-scope-stub-and-SetEnviro | Manager.StartTransientUnit (.scope stub, emits JobRemoved) + Manager.SetEnvironment (validated, stored) with unit tests | yes | candidate | PR-1: manager-env-and-getunit |
| systemd-user-shim | 0002-getunit-return-nosuchunit-for-unknown-units | Manager.GetUnit returns org.freedesktop.systemd1.Error.NoSuchUnit for units neither on disk nor supervised (LoadUnit stays stub) | yes | candidate | PR-1: manager-env-and-getunit |
| systemd-user-shim | 0003-systemd1-ResetFailed-UnsetAndSetEnvironment-Version- | Manager.ResetFailed (no-op) + UnsetAndSetEnvironment + Version/Features properties; SetEnvironment now applied to spawned units (unit Environment= overrides) | yes | candidate | PR-1: manager-env-and-getunit |
| systemd-user-shim | 0004-startunit-requested-target-without-unit-file-fails | StartUnit returns FileNotFound when a requested .target has no unit file on the search path | yes | candidate | PR-3: target-activation-search-path |
| systemd-user-shim | 0005-systemd1-track-transient-scopes-listunits-killunit | StartTransientUnit scopes tracked: GetUnit (ActiveState=active), ListUnits, StopUnit/KillUnit removal; KillUnit signals supervised services | yes | candidate | PR-2: transient-scopes-list-kill |
| systemd-user-shim | 0006-startunit-start-target-wants-requires-track-targets | StartUnit on a target with a unit file starts its Wants=/Requires= services (unit files + .wants/.requires dirs, systemd user search path, SYSTEMD_UNIT_PATH); reached targets tracked (ActiveState, ListUnits, StopUnit) | yes | candidate | PR-3: target-activation-search-path |
| systemd-user-shim | 0007-systemd1-job-signals-oneshot-wait-remain-after-exit | Emit Manager JobNew/JobRemoved (done/failed) for StartUnit/StopUnit/StartTransientUnit; await Type=oneshot ExecStart to completion; parse and track RemainAfterExit=yes (ActiveState=active/SubState=exited) | yes | candidate | PR-4: job-signals-oneshot-remain |
