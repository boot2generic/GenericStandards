# PLAN.md Template

Use this structure for the `PLAN.md` written at the project root. Adapt section depth to
the size of the project — a small project may have one phase; a large one, several. Keep
it scannable.

```markdown
# <Project> — Build Plan

## Goal
<one or two sentences: what the finished project does>

## Definition of done
<how we'll know it's complete and working — the top-level acceptance criteria>

## Non-goals
- <explicitly out of scope>

## Constraints
- <deadlines, required tech, performance/security needs, external dependencies>

## Risks & unknowns
- <risk> — <mitigation or the spike task that investigates it>

---

## Phase 1 — <name>
Goal: <what this phase delivers>

### Milestone 1.1 — <demonstrable increment>
- [ ] **T1** <task title> — _acceptance:_ <how we know it's done> — _deps:_ none — _size:_ S
- [ ] **T2** <task title> — _acceptance:_ <criterion> — _deps:_ T1 — _size:_ M

### Milestone 1.2 — <demonstrable increment>
- [ ] **T3** <task title> — _acceptance:_ <criterion> — _deps:_ T2 — _size:_ L

## Phase 2 — <name>
Goal: <what this phase delivers>

### Milestone 2.1 — <demonstrable increment>
- [ ] **T4** <task title> — _acceptance:_ <criterion> — _deps:_ T3 — _size:_ M

---

## Progress log
<!-- One terse line per completed task. Archive/collapse finished phases so this stays
     small — PLAN.md is re-read often during the build. -->
- <date> — Completed T1: <one-line note>
```

## Conventions

- **Task IDs** (`T1`, `T2`, …) are stable references — `project-update` cites the ID it's
  implementing, and dependencies refer to IDs.
- **Checkboxes** track completion: `- [ ]` pending, `- [x]` done. `project-update` ticks
  the box and appends to the progress log when a task passes validation.
- **Acceptance criteria** should be observable — a passing test, a working command, a
  visible behavior — not "looks good." Include edge-case handling and doc updates in task
  acceptance criteria so execution ships finished increments, never stubs or deferred
  polish.
- **Size** is relative effort (S/M/L), not a time estimate.
- Keep dependencies explicit so the build order is unambiguous.
- **Each feature task's acceptance is a test** that runs through `project-maintain`; the
  full suite runs every time as a regression check.
- Include a milestone to **establish the regression test suite** once core functionality
  works (e.g. `- [ ] **T-REG** Establish end-to-end regression suite — _acceptance:_ suite
  covers all shipped features and passes — _deps:_ <core tasks>`).
- **Spike tasks** record their outcome in `research/<topic-slug>/findings.md`
  (Question / Method / Results / Recommendation; supporting scripts and data in
  `artifacts/`) — the acceptance criterion is that the findings answer the spike's
  question.
