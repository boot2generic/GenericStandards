---
name: project-build
description: >-
  Build a project from its PLAN.md using a coordinated team of subagents working
  iteratively, section by section. Triggers: "build the project", "build out the plan",
  "start building", "execute the plan", "have the agents build this", "work through
  PLAN.md". Orchestrates five subagents — tasking-agent (splits the plan into small
  testable chunks), coder-agent (implements each chunk), testing-agent (validates and
  reports breakage), user-agent (UX pass), adversary-agent (security red-team at
  milestone close) — looping until each section works. Asks up
  front about checkpoints and which model each agent uses, and escalates blockers. Use
  after project-plan produced a PLAN.md. For a single isolated change use project-update;
  for just running the gate use project-maintain.
allowed-tools: Agent, Read, Write, Edit, Glob, Grep, Bash
---

# Project Build

Orchestrate a team of subagents to build the project from `PLAN.md` iteratively — small
chunk by small chunk, each validated before the next. You are the **orchestrator**: you
dispatch the agents in sequence, pass their outputs along, and keep the build on track.
You do not write the feature code yourself — the agents do.

## The team

| Agent | Role |
|---|---|
| `tasking-agent` | Reads `PLAN.md`, picks the next task by dependency order, splits it into small testable chunks. |
| `coder-agent` | Implements one chunk to the standards, adds tests, never one-shots the project. |
| `testing-agent` | Validates the chunk's intended functionality, runs the full regression gate, reviews the code, reports precise breakage. |
| `user-agent` | Exercises the built result as a real user (adapting to app/CLI/library) and reports UX issues. |
| `adversary-agent` | Red-teams the project's own app — tries to misuse it to cause harm — and reports security/abuse findings for remediation. |

## Before you start

1. Read `.standards/shared/standards-digest.md` and `PLAN.md` (if missing, run `project-plan` first).
2. Run `.standards/shared/detect-stack.sh` once and save commands in `.standards/shared/project-context.md`.
3. Run `.standards/shared/safe-run.sh check` before spawning subagents; never exceed `RECOMMENDED_MAX_SUBAGENTS` (serialize when `ADMIT=no` or `<= 1`).

## Step 1 — Agree on checkpoints, models, and live visibility (ask the user)

Before building, **ask the user three things** and honor them for the whole run:

**a) Checkpoints & blockers**
- Do they want **checkpoints** (pause for review/sign-off), or a hands-off run?
- If checkpoints: **how often** — after every task, at each milestone, or every N chunks?
- **Blocker policy**: by default, when the team hits a blocker it can't resolve, **stop and
  ask the user how to proceed**. Record any different preference (e.g. "make your best call
  and note it").

**b) Per-agent model** — let the user pick which model each agent uses, with canonical
alias defaults (so local LLMs via vLLM/llama.cpp/Ollama, Antigravity `inherit`/`pro`/`flash`,
and CLI coding harnesses route seamlessly without hardcoded vendor model IDs):

| Agent | Default model alias |
|---|---|
| `coder-agent` | **`opus`** (or `inherit` on Local LLM / Antigravity) |
| `testing-agent` | **`opus`** (or `inherit` on Local LLM / Antigravity) |
| `tasking-agent` | **`sonnet`** (or `inherit` on Local LLM / Antigravity) |
| `user-agent` | **`sonnet`** (or `inherit` on Local LLM / Antigravity) |
| `adversary-agent` | **`opus`** (or `inherit` on Local LLM / Antigravity) |

These match each agent's frontmatter default. If the user overrides any, pass the chosen
model in that agent's dispatch for the whole run.

**c) Live visible testing (Herdr panes / tmux tabs)**
- Ask how they want to watch tests, scripts, and views run live via
  `.standards/shared/live-runner.sh` / `.standards/shared/run-gate.sh`:
  - **`tab`** *(default)* — reuse a background `live:gate` / `live:ux` tab in tmux or
    Herdr without stealing focus.
  - **`pane`** — split a side pane beside the active window (closes after hold delay on pass).
  - **`milestones-only`** — run inline per chunk; show live panes only at milestone UX/security passes.
  - **`off`** — headless inline output only.

## Step 2 — The build loop

Work through `PLAN.md` in dependency order. For each unit of work:

1. **Task out the next chunk.** Dispatch `tasking-agent` to return the NEXT small, testable
   chunk spec (intent, scope, acceptance).
2. **Implement it.** Dispatch `coder-agent` with that chunk spec. It implements only that
   chunk to the standards and adds tests.
3. **Validate it — at the right depth (don't re-run the whole gate every round):**
   - On a **fix iteration**, tell `testing-agent` to run a **fast check** (lint +
     type-check + the chunk's tests) — cheap confirmation the fix worked.
   - When the fast check passes, have it run the **full regression gate** once to declare
     the chunk done.
   - **If FAIL:** send the precise "TO FIX" list back to `coder-agent`, then re-validate
     (fast). **Loop coder ↔ testing until PASS.** The coder fixes *code*; existing tests
     are never edited to force a pass (regression policy).
   - **Cap the loop at 3 fix rounds.** If still failing, stop and escalate to the user per
     the blocker policy rather than burning rounds.
4. **Advance the plan.** When a task is fully complete, tick its `PLAN.md` box and add a
   **one-line** progress-log entry (keep it terse — it's re-read each chunk). Update
   `project-context.md` if the chunk established a new convention or key location.
5. **UX pass at milestone boundaries.** When a milestone's chunks are all built and green,
   dispatch `user-agent` to exercise the result and report UX issues. **Fix reachable
   friction immediately:** route blocking, annoying, and actionable polish issues (unclear
   errors, missing help flags, awkward defaults, doc mismatches) straight through tasking
   → coder → testing instead of handing rough edges back to the user. Escalate only
   genuine product or scope trade-offs. The full regression gate runs once at milestone
   close.
6. **Security stage at milestone boundaries (and before final wrap-up).** Dispatch
   `adversary-agent` to red-team the project's own app — it tries to misuse/abuse it to
   cause harm and reports security findings by severity. Then **remediate through the
   normal team flow**:
   - Hand every actionable finding (critical, high, and reachable medium/low hardening
     gaps) to `tasking-agent`, which turns each into a concrete **fix chunk** (a permanent
     solution that closes the gap while preserving intended functionality — never a
     workaround).
   - `coder-agent` implements the fix; `testing-agent` validates it **both ways** — the
     gap is closed *and* existing functionality still passes the regression gate (including
     `RS105` zero dangling TODOs and `PS114` zero stubs/vacuous tests). Add a test that
     locks the fix in where feasible.
   - Re-dispatch `adversary-agent` on the patched area to **confirm the gap is actually
     closed** and didn't move elsewhere. Treat critical/high findings as blocking.

Repeat until the plan (or the agreed checkpoint segment) is complete.

## Step 3 — Checkpoints & blockers

- **At each agreed checkpoint**, stop and summarize for the user: what was built, gate
  status, UX findings, and what's next. Wait for sign-off before continuing.
- **On a blocker** (ambiguous requirement, failing approach the team can't resolve,
  missing dependency/credential, a design decision): **stop and ask the user how to
  proceed** — unless they set a different blocker policy in Step 1. Don't thrash silently
  or guess on consequential decisions.

## Step 4 — Wrap up

Before declaring the build done, run a **final whole-app security pass** with
`adversary-agent` and remediate any critical/high (and reachable medium/low) findings
through the tasking → coder → testing flow above. Confirm **boil-the-lake completeness
and intent integrity**: zero dangling `TODO`/`FIXME` markers (`RS105`), zero blanket
linter/type suppressions (`RS106`), zero stub functions or vacuous tests (`PS114`), zero
unapproved collateral breakage outside `PLAN.md` scope, and fully synchronized
docs/`CHANGELOG.md`. If any unrelated platform rewrite ("ocean") surfaced during the
build, flag it explicitly as separate future scope rather than pursuing it silently. Then
report: tasks completed, overall gate status, the user-agent's UX read, and the **security
posture** (findings and what was closed). If the user now
considers the project in a good working state, suggest establishing the **regression
suite** (per the Testing & regression policy) so future updates stay compatible. Then
individual later changes go through `project-update`, and ongoing health checks through
`project-maintain`.

## Orchestration notes

- **Multi-harness dispatch** — use the subagent mechanism available in the current LLM harness:
  - **CLI subagent harnesses (Agent tool):** dispatch referencing `.standards/agents/<role>.md`
    and canonical model aliases (`opus`, `sonnet`, `inherit`).
  - **Antigravity (`agy`):** define each role once via `define_subagent` (loading the body
    of `.standards/agents/<role>.md`; `EnableWriteTools=false` for `tasking-agent`,
    `EnableWriteTools=true` for `coder-agent`, `testing-agent`, `user-agent`,
    `adversary-agent`), then dispatch with `invoke_subagent(..., Model="inherit")`.
  - **Herdr worker panes (`hc`) / Local-LLM single-session mode:** when running on a
    resource-constrained local LLM or harness without subagent tools, either launch visible
    workers with `hc run --bg --name <role>` or execute the exact same strict role sequence
    inline (`[ROLE: tasking-agent]` → `[ROLE: coder-agent]` → `[ROLE: testing-agent]`),
    always validating mechanically with `.standards/shared/run-gate.sh` so nothing is skipped.
- Feed each agent the previous agent's structured output. They coordinate *through you*;
  you are the message bus between coder and tester.
- **Write dispatch prompts cache-friendly.** Put the **stable prefix first** and the
  **variable, per-chunk content last**, so repeated dispatches of the same agent reuse the
  cached prefix:

  ```
  [STABLE PREFIX — keep byte-identical across the run]
    <standards digest, embedded once> + <stack commands from project-context.md>
  [VARIABLE — changes per chunk/round, goes last]
    <the chunk spec / the coder handoff / the TO-FIX list>
  ```

  Embedding the digest + stack commands here also means the agents don't each re-read those
  files. Keep the prefix identical (same wording/order) so the cache actually hits.
- Keep chunks small — if the coder reports a chunk ballooned, route it back to
  `tasking-agent` to split further.
- **Subagent memory admission:** Before parallel fan-out or milestone stages, re-check
  `.standards/shared/safe-run.sh check` and cap concurrent subagents to
  `RECOMMENDED_MAX_SUBAGENTS` (run sequentially if `<= 1` or `ADMIT=no`).
- **One validation path.** Objective validation runs once per chunk via `testing-agent`
  (`.standards/shared/run-gate.sh`, which bounds each step via `safe-run.sh`). Do **not**
  also invoke `project-maintain` yourself on the same chunk.
- **Never run git**, and instruct nothing to. Version control is the user's.

## Output contract (mandatory final block)

End every checkpoint and final wrap-up with this exact structured summary:

```
STATUS: CHECKPOINT | BUILD COMPLETE | BLOCKED
COMPLETED TASKS: <PLAN.md task IDs completed this segment>
GATE & HYGIENE: <latest run-gate.sh verdict + live view tab/pane>
UX & SECURITY READ: <user-agent summary + adversary-agent findings closed/open>
DOCS & CHANGELOG: <updated / N/A>
NEXT STEP: <next PLAN.md task or project-release>
```
