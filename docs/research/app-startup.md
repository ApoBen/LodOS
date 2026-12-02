# Phone app startup profile (T320)

Measured on the connected POCO X7 Pro in the app's normal phosh desktop, using the first `xdg_toplevel` configure followed by its configured buffer attach+commit as the mapped-window marker. Cold clears the app's private XDG cache; warm retains it. Times include `adb run-as` / proot launch overhead, so they are end-to-end guest launch measurements, not just GTK initialization. Each entry is one run; small differences should be repeated before choosing a default.

Control Center was skipped because `gnome-control-center` is not installed in the phone rootfs. The installed apps were Nautilus, Text Editor, and Calculator.

| App | Cold ms | Warm ms | Cairo ms | NGL ms | A11y off ms | GIO local ms | Tracker off ms | fc-cache first ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Nautilus | 10,308 | 8,966 | 8,417 (-549) | 8,988 (+22) | 9,035 (+69) | 8,929 (-37) | 8,990 (+24) | 9,093 (+127) |
| GNOME Text Editor | 4,019 | 1,484 | 871 (-613) | 1,522 (+38) | 1,498 (+14) | 1,601 (+117) | 1,512 (+28) | 1,712 (+228) |
| GNOME Calculator | 4,588 | 1,437 | 859 (-578) | 1,525 (+88) | 1,493 (+56) | 1,595 (+158) | 1,605 (+168) | 1,815 (+378) |

Parentheses show the A/B run minus that app's warm baseline; negative is faster. Cairo and NGL set `GSK_RENDERER=cairo` and `GSK_RENDERER=ngl`; accessibility uses `GTK_A11Y=none NO_AT_BRIDGE=1`; GIO uses `GIO_USE_VFS=local`; Tracker uses `TRACKER_DISABLE=1`; the font-cache comparison runs `fc-cache -f` before launch. Environment-only runs do not install or remove packages.

## Causes

1. **Cairo is the only renderer setting that improved these runs.** Cairo saved 613 ms for warm Text Editor, 578 ms for Calculator, and 549 ms for Nautilus. Explicit `GSK_RENDERER=ngl` was 22–88 ms slower than baseline. `GSK_RENDERER` was unset in the normal desktop; the actual default renderer was not logged.
2. **Cold app initialization/cache work costs about 1.3–3.2 s beyond warm.** Nautilus cold-to-warm saved 1,342 ms; Text Editor 2,535 ms; Calculator 3,151 ms. `fc-cache -f` did not improve these app launches: the A/B runs were 127–378 ms slower than warm. Six fontconfig cache files already existed.
3. **Nautilus remains slow after warm-up.** Its warm mapped window was 8,966 ms, versus 1,437–1,484 ms for the other apps. Its Cairo run improved 549 ms but left an 8.4 s startup.
4. **D-Bus contains missing-service lookups, but no measured 25 s wait.** During the two monitored Nautilus launches, `dbus-monitor` observed 1,173 method calls, 120 `StartServiceByName` calls, 48 `ServiceUnknown` errors, and 96 `NameHasNoOwner` errors across the session. There were no `NoReply` errors; all matched calls returned within 79 ms. Missing `org.freedesktop.portal.Desktop` was requested repeatedly. GVFS and its volume-monitor services were present. The trace also contains successful Tracker3 queries, so Tracker is active even though the `tracker3` CLI is missing. These bus events do not account for a 25 s wait.
5. **Syscall attribution is incomplete.** `strace` is not installed in the private rootfs, so no syscall time/count profile was available without changing packages. `dbus-monitor` and `fc-cache` were available. The app runs with `GSETTINGS_BACKEND=memory`, inherited from the normal phosh session. `GSK_RENDERER` was unset.

## Fix tasks

1. **Evaluate Cairo as the phone GTK renderer default.** Follow-up: set only the candidate desktop environment and rerun this matrix; accept if the three apps have no startup regressions and the median warm mapped-window time improves, while checking screenshots for rendering defects.
2. **Remove repeated activation attempts for absent portal services.** Follow-up: add a guest-side portal stub or desktop setting in a separate task; accept if Nautilus no longer emits `ServiceUnknown` for `org.freedesktop.portal.Desktop` and its mapped-window time does not regress.
3. **Attribute Nautilus's remaining warm delay.** Follow-up: provide a permitted syscall profiler or proot timing instrumentation; accept with a syscall/time summary that accounts for the measured launch interval and identifies the dominant guest-side work.
