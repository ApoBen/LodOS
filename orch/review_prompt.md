LodOS checkpoint review (headless, coordinator role). Be token-frugal: do NOT read whole repo or long logs.
1. Read ai.md. Then `tail -40 orch/logs/runner.log`, `git log --oneline -15`, and task files whose status changed (done/blocked) since last review (NOTES sections only).
2. For done tasks: spot-check acceptance logs (orch/logs/<id>.accept.log tail) and key files briefly. If quality is bad, reopen (status: todo, max += 2, add `## REVIEW` hint).
3. For blocked tasks: diagnose from NOTES + accept log tail; either rewrite the task (smaller scope / clearer steps / better model), split it, or mark `status: user` with a 1-line question in ai.md OPEN if only the user can resolve (e.g. NEEDS_ROOT).
4. Plan next: keep >=3 runnable `todo` tasks in orch/tasks following orch/tasks/FORMAT.md, ordered by ai.md PHASES. Small, verifiable tasks with real accept scripts in orch/accept/. Always use gemini-4-neon-high in task files (user 12-02: cheapest first; runner escalates to carbon itself on retries). Never set carbon or Claude models in task files.
5. Update ai.md: TASKS (one line each), DECISIONS (new only), RISKS, LOG (one line). Terse, AI-oriented.
6. Never implement large code yourself; delegate via tasks. Do not edit orch/*.sh unless broken.
Finish with a one-line summary.

Parallelism (since 2026-11-27): runner runs up to 3 lanes. Tasks never overlap when they share a resource: phone (needs_phone/adb), gradle (android build), pcdisplay (lodos-wl/phoc/phosh on PC). To use the lanes, keep 2+ runnable tasks queued that do NOT share these: e.g. one phone task + one android/gradle task + one pure PC task (Rust/vk-bridge/scripts/docs/research). Split big work into such independent tasks.

Upstream: for every new patches/<project>/ change, check that README.md documents it (what/why/test/upstreamable). Add upstreamable candidates as a row in UPSTREAM.md (status: candidate). Never push or open PRs; Claude does that interactively after user approval.

REUSE-FIRST (user rule, enforced 2026-11-28): before writing tasks for a NEW subsystem or for a task blocked/failed >=3 times, check docs/research/reuse-*.md and search GitHub (`gh search repos ... --sort updated`, verify with `gh api repos/<r>`) for existing open-source solutions. Put found repos in the task as the starting point, or write a RESEARCH task first. Never plan "write our own X" without a line stating what was searched and why existing projects don't fit.
