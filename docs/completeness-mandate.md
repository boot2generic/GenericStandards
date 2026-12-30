# Completeness, Scope, and Intent Integrity

This page defines the **Boil the Lake, Flag the Ocean** scope rule and the **No-Cheat & Intent-Integrity Clause** enforced across every skill, subagent, and gate script.

Parent: [README.md](../README.md)

## Plan Once: Boil the Lake, Flag the Ocean

The marginal cost of completeness is near zero with AI. Align once during `project-plan`, deliver 100% of the bounded task in front of you, and stop silent scope creep before it starts.

| Scope Class | Definition | Required Action |
|---|---|---|
| **Lake** (in scope) | 100% coverage of the requested task: permanent implementation, edge cases, error paths, impacted callers, behavioral tests, and updated docs. | **Boil completely.** Never offer to "table this for later", ship workarounds, or leave dangling stubs. |
| **Ocean** (out of scope) | Unrequested multi-subsystem refactors, framework migrations, or platform rewrites outside the task boundary. | **Flag explicitly.** Record as separate scope or a future `PLAN.md` phase for user sign-off; never pursue silently. |

## No-Cheat and Intent-Integrity Clause

Take the user's original product intent seriously. Never game tests, metrics, or quality gates in ways that compromise real accuracy or break adjacent behavior.

| Context | Encouraged | Prohibited |
|---|---|---|
| **App & Feature Development** (`project-build`, `project-update`, `project-debug`, `coder-agent`) | Creative algorithms, cleaner internal architecture, and better UX that faithfully satisfy original product intent. | Hardcoding outputs for test inputs, silently downgrading hard requirements into mocks, breaking unrelated features outside scope, weakening linter/type configs, tampering with `.standards/shared/` referees, or adding blanket suppressions (`RS106`). |
| **Vulnerability & Security Research** (`project-research`, `project-audit`, `adversary-agent`) | Creative assumption-breaking, unexpected inputs, and local adversarial PoCs against the project's own build or inside `research/<topic>/`. | Fabricating PoC output, misreporting theoretical risks as confirmed exploits, attacking external targets, or importing `research/` into `src/`. |

## Non-Negotiable Execution Rules

1. **Plan upfront (`project-plan`):** Resolve requirements, edge cases, ergonomics, and `Non-goals` before coding so execution runs without repeated follow-up prompting.
2. **Search before building:** Inspect existing patterns, callers, types, and sibling bugs across the codebase before editing.
3. **Permanent fixes only:** Never ship a workaround, blind retry, or surface mask when the root-cause solution is reachable.
4. **Preserve surrounding accuracy:** Never alter or break unrelated features, schemas, CLI flags, or public interfaces to simplify a task.
5. **Test before shipping:** Run `shared/run-gate.sh` and confirm every applicable check exits `0`.

## Mechanical Gate and Hook Enforcement

| Control | Script | What It Enforces | Allowed Exemptions |
|---|---|---|---|
| `RS105` | `shared/check-repo-standards.py` | Blocks comment-prefixed `TODO`, `FIXME`, `HACK`, and `XXX` markers in production code. | `repo-std: ignore`; `tests/` and `research/`. |
| `RS106` | `shared/check-repo-standards.py` | Blocks blanket linter/type suppressions (`# ruff: noqa`, bare `# noqa`, bare `# type: ignore`, `@ts-ignore`, `@ts-nocheck`, `/* eslint-disable */`, `#![allow(warnings)]`). | Scoped rule codes (`# noqa: E402`, `# type: ignore[code]`, `@ts-expect-error`), `repo-std: ignore`, `tests/`, and `research/`. |
| `PS114` | `shared/check-python-standards.py` | Blocks Python stub functions (`pass`, `...`, `raise NotImplementedError`) and vacuous tests (`pass`, `...`, `assert True`). | `@abstractmethod`, `@overload`, `Protocol`, explicit `# noop`, and `research/`. |
| Referee Guard | `shared/guard-command.py` | Hard-blocks (`deny`) edits to installed `.standards/shared/` gate scripts; prompts (`ask`) before editing existing tests or linter/type configs. | `.standards/shared/project-context.md`, creating new config/test files, pure test appends, `.standards/.allow-{test,config}-edit`. |
