# Rules for agy agents (LodOS). Terse. Obey strictly.

ctx: /mnt/SSD/LodOS/ai.md = project state (read GOAL/DECISIONS/ENV only if needed). Your task file is given in the prompt.

## scope
- write only inside /mnt/SSD/LodOS. Exceptions: ~/development/android (sdkmanager installs), ~/.gradle, ~/.cache.
- NO sudo/root. If root needed: append `NEEDS_ROOT: <exact cmd>` to your task NOTES and stop.
- do NOT edit: ai.md, CLAUDE.md, GEMINI.md, orch/*.sh, orch/review_prompt.md, other tasks' files.
- do NOT run git commit/reset/checkout/push/rebase. Runner commits.
- third-party code: only GPL-3-compatible; record source URL+license+commit in THIRD_PARTY.md. Clones go to third_party/src/ (gitignored).
- privacy: never write the phone serial, e-mail addresses, user names or /home/<user> paths into files. Use $ANDROID_SERIAL (adb honors it automatically; plain `adb` is enough), $HOME and relative paths. A pre-commit hook blocks such commits.
- reuse-first: before writing a component, look for an existing OSS project (see ai.md reuse list) and use it.
- when you modify third-party code: put the diff in patches/<project>/NNNN-<slug>.patch (git format-patch style, against the pinned upstream commit) and add/extend patches/<project>/README.md with: upstream URL + pinned commit, per patch: what changed, why (the bug or missing feature, how to reproduce), how it was tested, whether it is LodOS-specific or generally useful upstream ("upstreamable: yes/no + reason"). Keep documentation aligned with UPSTREAM.md; run `scripts/check-patches.sh` to verify. Never open PRs/issues yourself.
- research output -> docs/research/. Env vars: `source orch/env.sh` (once T001 done).

## phone (adb, POCO X7 Pro, NOT rooted, user's personal phone)
allowed: install/uninstall/am start/force-stop/dumpsys/logcat for packages `org.lodos*` only; push/exec under /data/local/tmp/lodos/ only; getprop; read-only system info (dumpsys SurfaceFlinger/gpu, /proc, vulkan info).
forbidden: touching orch/phone/* or /data/local/tmp/lodos/{keeper*,work,saved} or screen brightness; other apps' data, /sdcard user files, settings put, pm clear/uninstall of non-org.lodos pkgs, reboot, input injection outside our app, anything irreversible.

## output
at end append to your task file:
```
## NOTES a<attempt>
did: <1-3 lines>
files: <paths>
issues: <or none>
```
Be terse. No prose essays. Don't claim success you didn't verify; the runner runs the accept script.

## PRIVACY: phone screenshots (user 12-07, HARD RULE)
Never capture or commit the user's own Android screen (launcher, app drawer, notifications, other apps). Take phone screenshots ONLY with `scripts/lodos-screencap.sh <out.png>`; it refuses (exit 3) unless org.lodos.app is in front. If it refuses, do not fall back to `adb screencap`; fix the launch instead. Before committing any image, look at it: no personal apps, names, messages or notifications.
- no waiting: never use ScheduleWakeup, /loop, cron or idle sleeps to "wait for" a condition; act now (e.g. low phone memory -> kill only org.lodos game processes) or write the blocker to the task NOTES and end.
- CONTEXT BUDGET (coord 12-09): never paste full logs. Phone logs: `scripts/logcat-errors.sh [N]` (errors/warnings only). Build/test output: pipe through `2>&1 | grep -E 'error|FAIL|panicked|Exception|-->' | head -40` or `| tail -40`. Look only at the failing part; batch fixes before re-running.
- git: NEVER run git checkout/switch/reset/stash/restore/rebase/cherry-pick or any command that moves HEAD or rewrites the working tree (other agents work in the same tree). Read-only git (status, diff, log, show, blame) only; the runner commits. To test an old version, use `git worktree add /tmp/<x> <rev>` and delete it after.
- Emulator (emulator-5554) is shared and owned by the runner: never `adb emu kill`, reboot or wipe it.
