---
name: project-adopt
description: >-
  Onboard an existing, legacy, or cloned repository into GenericStandards safely without
  breaking working behavior. Triggers: "onboard this repo", "adopt standards on this
  existing project", "bring this repo up to standard", "initialize project-context for
  this codebase". Maps existing conventions into project-context.md, runs a non-mutating
  baseline inventory, adds protective AI-tooling/.env gitignore shields, and creates a
  phased migration PLAN.md (characterization tests before refactors).
allowed-tools: Bash, Read, Write, Edit, Glob, Grep
---

# Project Adopt

Bring an **existing** (brownfield) repository onto GenericStandards cleanly — **without**
triggering a destructive big-bang rewrite or breaking working behavior.

## Before you start

1. Read `.standards/shared/standards-digest.md`.
2. Run `.standards/shared/detect-stack.sh` to detect every stack and polyglot subdirectory.

## Phase 1 — Read-Only Discovery & Baseline Debt Inventory

Do **not** edit application source files yet. Run read-only checks to capture ground truth:

1. Explore the repo structure (`README.md`, manifests, entrypoints, existing tests, CI).
2. Run `.standards/shared/run-gate.sh --skip-install` (read-only format check + hygiene +
   repo-std + lint + type-check + tests) to capture the **exact starting baseline** —
   pre-existing lint/type/standards debt is recorded, not fixed in a chaotic sweep.
3. Identify existing project conventions (naming, folder layout, logging, error handling)
   that `coder-agent` and `project-update` must respect.

## Phase 2 — Populate `.standards/shared/project-context.md`

Update `.standards/shared/project-context.md` with factual, concise entries:
- Detected stack(s) and exact commands from `detect-stack.sh`.
- Existing conventions in use (mirror, don't fight the codebase).
- Key file locations (entrypoints, config, core modules, test suites).
- Baseline debt summary (e.g., `ruff: 42 pre-existing warnings`, `tests: 18 passing`).

## Phase 3 — Protective Shields (propose and get user approval first)

Propose adding non-breaking protective files that do not alter application behavior:
- Append the AI-tooling & `.env` block to `.gitignore` if missing (`.standards/`,
  `.claude/`, `CLAUDE*.md`, `.agent/`, `.agents/`, `AGENTS*.md`, `GEMINI.md`, `.herdr/`,
  `.cursor/`, `.aider*`, `.env`, `.env.*`, `!.env.example`).
- Ensure `.standards/settings.json` (when installed via `install.sh --project`) sets
  `"includeCoAuthoredBy": false` and `"attribution": {"commit": "", "pr": ""}` (merged
  safely, never overwriting existing keys).

## Phase 4 — Phased Migration Roadmap (`PLAN.md`)

Draft or update `PLAN.md` with a safe, incremental hardening order:
1. **Phase 1 — Characterization & Regression Safety Net:** Add tests locking in current
   working behavior *before* refactoring anything.
2. **Phase 2 — Hygiene & Security Blockers:** Remediate any `HG101`–`HG104` / `PS112`–`PS113`
   or high-severity risks first.
3. **Phase 3 — Incremental Standards Alignment:** Adopt formatting, docstrings, logging, and
   type-checking module-by-module as files are touched (via `project-update` / `project-build`).

Never run mutating git commands.

## Output contract (mandatory final block)

```
STATUS: ADOPTED | PROPOSAL PENDING APPROVAL
DETECTED STACKS: <stacks + workdirs from detect-stack.sh>
BASELINE INVENTORY: hygiene=<status> · repo-std=<status> · lint=<status> · tests=<status>
CONTEXT & SHIELDS: <project-context.md updated; .gitignore / settings.json status>
MIGRATION PLAN: <PLAN.md phases summary>
NEXT STEP: <exact first task to run via project-update or project-build>
```
