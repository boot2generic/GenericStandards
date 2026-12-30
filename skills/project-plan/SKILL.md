---
name: project-plan
description: >-
  Produce a written, step-by-step implementation plan (PLAN.md) for building a project or
  large piece of work. Triggers: "plan this project", "break this into phases", "make an
  implementation plan", "what's the roadmap", "how should we build this", "create
  milestones", "sequence the work". Has a discovery conversation about the problem, goal,
  and approach, then decomposes the work into phases/milestones/tasks with dependencies
  and acceptance criteria and writes PLAN.md. Language-agnostic. NOT for implementing
  features (use project-build or project-update) or running validation (use
  project-maintain).
allowed-tools: Read, Glob, Grep, Bash, Write, Edit
---

# Project Plan

Turn a goal into a written, reviewable build plan: phases → milestones → tasks, each with
an acceptance criterion, sequenced by dependency. The output is a `PLAN.md` at the
project root that `project-update` then executes one task at a time.

## Before you start

1. Read `.standards/shared/standards-digest.md` — the condensed rules and lifecycle this plan
   feeds into. Consult the full `.standards/shared/project-standards.md` only if needed.
2. If a repo already exists, **skim it** (read the README, `docs/`, and skim `src/`) so
   the plan fits what's actually there. Run `.standards/shared/detect-stack.sh` to know the
   stack. For a brand-new project, note that `project-setup` should run first.
3. If a `PLAN.md` already exists, read it — you're likely revising or extending it, not
   starting over.

## Phase 1 — Discovery conversation

Before planning, **have a real conversation with the user** — don't fire off one big
questionnaire and move on. Ask a few questions, listen to the answers, and ask the
natural follow-ups they raise. Work through these areas, in roughly this order:

1. **The problem.** What problem are they actually trying to solve? Who has it and why
   does it matter? Get to the underlying need, not just the requested solution.
2. **The goal / outcome.** What does success look like? What should be true when this is
   done that isn't true today? This becomes the definition of done.
3. **How they want it done.** Preferences and constraints on the approach — tech choices,
   architecture leanings, things to avoid, deadlines, performance/security needs,
   dependencies on other systems or people. Also pin down **non-goals** (what's
   explicitly out of scope).
4. **Edge cases, ergonomics, and deliverables upfront.** Resolve error handling, failure
   recovery, CLI/UI ergonomics, test expectations, and documentation deliverables now so
   the user does not have to keep prompting once building begins.

Keep it a dialogue: reflect back what you heard, surface ambiguities, and dig into
anything vague before it becomes a shaky assumption in the plan. Do not guess these — a
plan built on assumed requirements is worse than no plan.

## Phase 1b — Final suggestions before building

Once you understand the problem, goal, and desired approach, **share your
recommendations and get the user's sign-off before writing the plan**:

- Propose the approach you'd take and why, note trade-offs or alternatives worth
  considering, and flag anything in their stated approach you'd push back on or refine.
- Call out the biggest risks/unknowns you see and how you'd de-risk them.
- Confirm the user agrees with this direction. Only then move on to decomposition.

## Phase 2 — Decompose

Break the goal down into a hierarchy:

- **Phases** — large sequential chunks (e.g. "Foundation", "Core feature", "Polish").
- **Milestones** — a demonstrable, shippable increment within a phase.
- **Tasks** — the unit `project-update` implements. Each task gets:
  - a short imperative title,
  - an **acceptance criterion** (how you'll know it's done — ideally a test or observable
    behavior),
  - **dependencies** (which tasks must finish first),
  - a rough **size** (S / M / L) — not time estimates, just relative effort.

Keep tasks small enough to implement-and-validate in one `project-update` pass. Split
anything that touches many areas at once. **Boil lakes, flag oceans:**
- Plan **complete increments** for every in-scope task ("lakes") — acceptance criteria must
  cover real behavior, error/edge handling, tests, and matching docs rather than deferring
  reachable work to an unscheduled "future polish" bucket.
- Separate out-of-scope platform rewrites or unrelated multi-system changes ("oceans") into
  **Non-goals** or explicit future phases requiring user sign-off so execution never suffers
  silent scope creep.

**Build testing into the plan:**

- Every feature task is **validated as it's built** — its acceptance criterion is a test
  that runs through `project-maintain`, and the full suite runs each time as a regression
  check. Make this explicit in task acceptance criteria.
- Include a dedicated milestone to **establish a regression test suite** once the project
  reaches a confirmed good working state — a deliberate scheme that captures end-to-end
  functionality so all later feature updates stay compatible with old behavior. Place it
  after the core functionality is working (see the Testing & regression policy in
  `.standards/shared/project-standards.md`).

## Phase 3 — Sequence and de-risk

- Order tasks so dependencies come first and each milestone is reachable.
- Identify **risks and unknowns**. For anything genuinely uncertain (an unproven API, a
  design question, a performance worry), add a small **spike** task to investigate it
  before the work that depends on it. A spike's output is a
  `research/<topic-slug>/findings.md` (Question / Method / Results / Recommendation,
  with supporting files in `artifacts/` — see the Research standard); its acceptance
  criterion is that the findings answer the question the spike was created for.
- Call out where the plan assumes something that should be verified early.

## Phase 4 — Write PLAN.md

Write `PLAN.md` at the project root using the structure in `references/plan-template.md`.
Then present it to the user for review and iterate until they're happy. The plan is a
living document — `project-update` checks off tasks as they're completed.

Keep it concise enough to scan but detailed enough to execute: every task should be clear
enough that someone could pick it up and know when it's done.

## Handoff

When the plan is approved, tell the user their options for building it:
**"Run the `project-build` skill to have the agent team build the whole plan iteratively
(tasking → coder → testing → user), or use `project-update` for a single isolated change.
Either way, work is validated through `project-maintain` and tasks get checked off in
PLAN.md as they're completed."**

Remember: this skill only plans. It does not write feature code and does not run git.

## Output contract (mandatory final block)

```
STATUS: PLAN READY | AWAITING SIGN-OFF
PLAN FILE: PLAN.md
PHASES & TASKS: <N phases, M milestones, K tasks (including spikes + regression milestone)>
TOP RISKS / SPIKES: <key unknowns scheduled early, or "none">
NEXT STEP: Run project-build (agent team) or project-update (single task).
```
