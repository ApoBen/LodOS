Task file = orch/tasks/T###.md. Frontmatter lines parsed by runner (keep exact keys):
---
id: T###
title: <short, Turkish ok>
status: todo|doing|done|blocked|user
model: gemini-4-neon-high|gemini-4-carbon-high|...
attempts: 0
max: 3            # last attempt auto-escalates to carbon-high
needs_phone: yes|no
deps: T001,T002   # empty if none
accept: orch/accept/T###.sh   # exit 0 = pass; must be objective & cheap
impl: agy|codex|haiku|free|opus-lead   # optional best-fit implementer (a1-a2); empty = default chain
---
## GOAL / STEPS / OUTPUT  (terse, concrete paths)
Agents append `## NOTES a<n>`. Reviewer may append `## REVIEW`.
REUSE= line REQUIRED (tasks >= T441; runner skips without it): `REUSE=<project> <path/commit> vendored unchanged` or `REUSE=none: searched <queries>; <why existing projects don't fit>`. Vendor working code; never reimplement what an existing project already does.
