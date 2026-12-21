---
name: project-handoff
description: >-
  Save or restore a deterministic cross-agent and pre-compaction session checkpoint in
  .standards/shared/project-context.md. Triggers: "save handoff", "checkpoint state",
  "switching to agy / local llm / another agent", "prepare to compact", "where did we leave off".
  Captures active task, last gate verdict, touched files, locked user intent/decisions,
  and an exact copy-paste resume prompt so switching harnesses or sessions loses zero state.
allowed-tools: Bash, Read, Write, Edit, Glob, Grep
---

# Project Handoff

Create a crisp, machine-scannable checkpoint so you can switch seamlessly between
**Local LLMs**, **Antigravity (`agy`)**, **Herdr panes**, CLI/IDE coding agents, or a fresh
compacted session without repeating discovery or overriding locked decisions.

## Procedure

1. Read `.standards/shared/project-context.md` and `PLAN.md` (if present).
2. Inspect current read-only workspace state:
   - Run `git status --short` (read-only, if inside a git repo) to list exact modified and
     untracked files — never run mutating git commands.
   - Check the last `run-gate.sh` / test status (do not re-run a slow gate unless the user
     asked; record whether the current tree is verified or unverified).
3. Update (or create) the `## Session Handoff` section at the bottom of
   `.standards/shared/project-context.md` with these exact fields (overwrite previous handoff
   so the file stays compact and scannable):
   - **Timestamp & Harness:** date/time and active tool (e.g. `agy`, `local-llm`, `herdr`).
   - **Active Task / Chunk:** current `PLAN.md` task ID or feature scope.
   - **Completed Since Last Checkpoint:** terse bullet list of verified items.
   - **Last Gate Verdict:** `PASS` | `FAIL (<step>)` | `UNVERIFIED` + exact command run.
   - **Touched Files:** exact relative paths currently modified or created.
   - **Locked User Decisions & Constraints:** explicit design choices the next agent MUST
     NOT reverse (e.g., security boundaries, UI preferences, non-goals).
   - **Exact Next Step:** the single concrete action the next session should take first.
4. Print a ready-to-paste **Resume Prompt** in the Output Contract below.

## Output contract (mandatory final block)

```
STATUS: CHECKPOINT SAVED
CONTEXT FILE: .standards/shared/project-context.md
ACTIVE TASK: <task ID / goal>
LAST GATE VERDICT: <PASS | FAIL | UNVERIFIED>
TOUCHED FILES: <comma-separated list or "none">
LOCKED DECISIONS: <key user intent constraints preserved>
RESUME PROMPT:
  Read .standards/shared/project-context.md (Session Handoff) and PLAN.md, then continue from: <exact next step>.
```
