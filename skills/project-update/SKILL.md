---
name: project-update
description: >-
  Add a feature or make a single change to an EXISTING project, safely and to standard.
  Triggers: "add a feature", "implement X", "make this change", "extend the project",
  "wire up Y", "add an endpoint/command/module", or a one-off PLAN.md task. Detects the
  stack, locates and mirrors existing patterns, implements as small decoupled functions,
  adds tests, then validates via project-maintain (full regression) until green. For a
  full plan-driven build with the agent team use project-build; for a brand-new project
  use project-setup; for routine lint/test runs use project-maintain.
allowed-tools: Bash, Read, Write, Edit, Glob, Grep
---

# Project Update

Add a feature or make a change to an existing project, following the project's existing
conventions, with tests, validated through the standard gate. Keep changes small,
decoupled, and reviewable.

## Before you start

1. Read `.standards/shared/standards-digest.md` — code style, testing/regression, hygiene,
   and the "never touch git" rule in condensed form. Consult the full
   `.standards/shared/project-standards.md` only if you need detail.
2. Run `.standards/shared/detect-stack.sh` so you know the stack and its commands.
3. Read `references/safe-change-checklist.md` (this skill) and keep it in mind throughout.
4. If a `PLAN.md` exists, read it — the change is probably a task in it.

## Phase 1 — Scope the change

Pin down exactly what's being built before touching code:

- **What** the change does and **why**. If it maps to a `PLAN.md` task, cite the task ID
  and use its acceptance criterion.
- **Acceptance criterion** — the observable behavior or passing test that means "done."
- Confirm scope with the user if it's ambiguous or larger than a single coherent change.
  Split anything that's really several changes into separate updates.

## Phase 2 — Locate (search, don't guess)

Find where this belongs in the existing code:

- Search for the **analogous existing pattern** — a similar feature, module, endpoint, or
  command — and mirror its structure, naming, and wiring. Use Grep/Glob; read the
  neighbors. Do not invent a new pattern when the project already has one.
- Identify **every** caller, consumer, and public interface impacted across the codebase
  so no dangling references or half-wired paths remain. Note anything the change might
  break.

## Phase 3 — Implement (boil the lake, flag the ocean, zero cheating)

- Make the change following the existing conventions and the shared **code style**:
  small functions with one clear responsibility, descriptive 2–3 word names, casing
  correct for the language.
- **Boil the lake (100% completeness in scope):** Ship the permanent solution — never
  workarounds or stubs. Handle edge cases, invalid inputs, and failure paths in full.
  Leave zero dangling `TODO`/`FIXME`/`HACK` comments (`RS105`), zero blanket linter/type
  suppressions (`RS106`), and zero unimplemented stubs (`PS114`). Never offer to "table
  this for later" when completing it properly is within reach.
- **Flag the ocean (no silent scope creep):** Complete every thread required by the
  requested task, and flag any unrelated multi-module or platform rewrite as separate
  scope instead of silently expanding the diff.
- **No-cheat & intent integrity:** Honor the original product intent accurately. Never
  hardcode test-input special cases, silently downgrade hard requirements into mocks,
  weaken linter/type configs, or modify/break adjacent features outside scope just to
  force a pass. Creative algorithms and cleaner internal design that faithfully fulfill
  the user's intent are encouraged.
- **Resource & memory safety:** Stream or chunk large files, bound caches with finite
  integer `maxsize` (`PS115`), cap worker pools (`<= min(4, nproc)`), never detach
  unbounded `nohup`/`disown` jobs, and wrap heavy local test or script runs in
  `.standards/shared/safe-run.sh --mem auto --timeout 300 -- <cmd>`.
- Don't break existing public interfaces unless that's the explicit intent; if you must,
  call it out.

## Phase 4 — Add tests for the new functionality

- **Add real behavioral tests** covering both the happy path and edge/error cases implied
  by the acceptance criterion — never vacuous `pass` or `assert True` placeholders
  (`PS114`). A feature without tests is not done; never ask "would you like me to add
  tests?" — write them as part of the delivery.
- Mirror the `tests/` structure to `src/`.
- **Do not modify or delete existing tests to make them pass.** Existing tests are the
  regression safety net (see the Testing & regression policy in
  `.standards/shared/project-standards.md`). If a change requires touching an old test, that
  almost always means the new code broke old behavior — fix the new code first. Only edit
  an existing test when the behavior was *intentionally* changed, and only after
  **explicitly asking the user** about that specific test.

## Phase 5 — Validate with full regression (invoke project-maintain)

**Invoke the `project-maintain` skill** (or run `.standards/shared/run-gate.sh --live auto`
when the user wants to watch validation/views live in Herdr/tmux) to run the full gate
(hygiene → install → format → lint → type-check → test → build → cleanup). Do not
hand-roll the commands — maintain owns the sequence and the artifact cleanup.

- The test step runs the **entire suite**, not just the new tests — this is the
  **regression check** that proves the change broke nothing else.
- If anything fails, fix the **new code** (not the old tests) and run maintain again.
  **Loop until the gate reports PASS.**
- If a regression suite has been established (project in a confirmed good working state),
  it runs as part of the suite and must stay green.
- The cleanup step ensures no generated artifacts (`__pycache__/`, caches, etc.) are left
  behind; built artifacts remain in `build/` with versioned filenames.

## Phase 6 — Record and hand off

- Update the docs alongside the change: user-facing behavior → `docs/user-guide.md` and
  a `CHANGELOG.md` entry; structure/internals → `docs/developer-guide.md`.
- If a `PLAN.md` exists, tick the task's checkbox (`- [x]`) and append a one-line note to
  its **Progress log**.
- Report what changed (files, behavior) and suggest the next `PLAN.md` task.
- **Do not run git.** Suggest the user commit if they wish, but never invoke git yourself
  unless they explicitly ask.

## Output contract (mandatory final block)

```
STATUS: DONE | BLOCKED
CHANGED FILES: <files added/edited>
TESTS ADDED: <new test files/functions asserting the acceptance criterion>
GATE & HYGIENE: <run-gate.sh verdict + live view tab/pane if used>
DOCS & CHANGELOG: <docs/user-guide.md, docs/developer-guide.md, CHANGELOG.md status>
NEXT STEP: <next PLAN.md task or project-release>
```
