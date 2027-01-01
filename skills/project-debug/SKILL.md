---
name: project-debug
description: >-
  Deterministic root-cause debugging and crash triage workflow (Reproduce → Isolate →
  Fix → Lock In). Triggers: "debug this", "fix this bug", "why is this failing",
  "investigate this crash/segfault/traceback", "flaky test", "service is down". Never
  shotgun-edits code before reproducing the failure; enforces a ranked hypothesis table,
  a 2-attempt cap, minimal root-cause fix, mandatory regression test, and full gate pass.
allowed-tools: Bash, Read, Write, Edit, Glob, Grep
---

# Project Debug

Investigate and fix bugs, crashes, stack traces, and flaky tests deterministically —
never guess or shotgun-edit production code before proving the root cause.

## Before you start

1. Read `.standards/shared/standards-digest.md` and `.standards/shared/project-context.md`
   (if present).
2. Run `.standards/shared/detect-stack.sh` if stack commands aren't already in context.

## Phase 1 — Reproduce before touching `src/`

- **Observe the failure first (resource-bounded).** Run the failing test, CLI invocation,
  or minimal repro command inside `.standards/shared/safe-run.sh --mem 1G --timeout 120 -- <cmd>`
  (or `.standards/shared/live-runner.sh run --mem 1G --timeout 120 --name debug -- <cmd>`
  when a visible Herdr/tmux surface helps watch the failure/TUI/service live) so reproducing
  a memory leak, swap storm, or infinite loop cannot freeze the host harness.
- **For external crash dumps / hardware bugs** where live repro isn't possible on the
  current host, extract exact failing frames, library versions, and state evidence from
  the log/core before proposing any edit.
- Never edit production code until you have a concrete failure signature you can re-check.

## Phase 2 — Ranked Hypothesis & Evidence Table

Before editing, formulate **1–3 ranked hypotheses** and run the smallest read-only probe
needed to falsify or confirm the top candidate:

| # | Hypothesis | Confirming / Falsifying Probe | Observed Evidence |
|---|---|---|---|
| 1 | `<most likely root cause>` | `<exact read-only check>` | `<confirmed / ruled out>` |

- **2-attempt rule:** If two targeted fix attempts do not resolve the reproduced failure,
  **stop** and present the evidence + remaining hypotheses to the user instead of thrashing.

## Phase 3 — Permanent Root-Cause Fix & Sibling Sweep

- Fix the underlying defect permanently, never the symptom — **never** swallow exceptions
  (`except: pass`), add blind `sleep`/retry hacks, ship a temporary workaround when the
  real fix exists, or relax existing test assertions.
- **Sibling defect sweep:** Once the root cause is proven, `Grep` the repository for the
  exact same bug pattern in sibling modules/call sites and fix + test them in the same
  pass so the user does not hit the twin bug next.
- Keep the diff tightly focused on the root cause and its siblings; follow the project's
  existing conventions and code style (`standards-digest.md`).

## Phase 4 — Lock In Regression Proof & Run Full Gate

- Add a **new behavioral regression test** in `tests/` that reproduces the exact bug (must
  fail without your fix and pass with it; never vacuous `assert True`, `PS114`). Never edit
  or delete existing tests without explicit user approval.
- Run `.standards/shared/run-gate.sh --live auto` (or `--live off` in headless environments)
  to confirm hygiene, repo standards, lint, type-check, full test suite, and cleanup all
  pass.
- Update `CHANGELOG.md` (`### Fixed`) if user-visible behavior changed. Never run mutating
  git commands.

## Output contract (mandatory final block)

Always end your response with this exact structured summary:

```
STATUS: FIXED | BLOCKED
SYMPTOM: <observed error/crash/failing behavior>
REPRODUCTION: <exact command or test that reproduced it>
ROOT CAUSE: <file:line — concise factual explanation + evidence>
FIX & REGRESSION TEST: <changed src files + new test asserting the fix>
GATE & HYGIENE: <run-gate.sh verdict + live view tab/pane if used>
NEXT STEP: <exact next action for the user>
```
