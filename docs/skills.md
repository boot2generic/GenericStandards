# General LLM Skills

This page documents all 11 lifecycle skills shipped in `skills/`, their execution order, and the mandatory Output Contract format.

Parent: [README.md](../README.md)

## Skill Catalog

| Skill | Phase | Primary Purpose |
|---|---|---|
| `project-setup` | Initialize | Scaffold a new project deterministically with `scaffold-project.py` across 6 supported stacks. |
| `project-adopt` | Initialize | Onboard an existing repository safely by creating `project-context.md`, shields, and a phased `PLAN.md`. |
| `project-plan` | Design | Run discovery and produce a phased, dependency-ordered `PLAN.md` with acceptance criteria and spikes. |
| `project-research` | Design | Execute an isolated spike, benchmark, or investigation under `research/<topic>/findings.md` and `artifacts/`. |
| `project-build` | Implement | Orchestrate the 5-agent build team chunk by chunk until every section of `PLAN.md` passes. |
| `project-update` | Implement | Implement one isolated feature or change matching existing conventions, add tests, and run the gate. |
| `project-debug` | Troubleshoot | Reproduce failures first using a hypothesis table, a 2-attempt fix cap, a regression test, and the full gate. |
| `project-maintain` | Verify | Execute the deterministic quality gate (`run-gate.sh`) and run a dependency and security health check. |
| `project-audit` | Verify | Run a standalone read-only audit covering security, architecture, PII, and real controls versus theater. |
| `project-release` | Ship | Validate version numbers, `build/<name>-<version>`, `CHANGELOG.md`, and documentation, then print human-only Git commands. |
| `project-handoff` | Continuity | Write a cross-agent or pre-compaction state checkpoint into `shared/project-context.md`. |

## Standard Project Lifecycle

Use the skills in sequence for new repositories, or invoke specialized skills as needed during maintenance.

```text
New repo:       project-setup  ->  project-plan  ->  project-build  ->  project-maintain  ->  project-release
Existing repo:  project-adopt  ->  project-plan  ->  project-update ->  project-maintain  ->  project-release

Supporting loops:
  Spike / unknown risk   ->  project-research  (writes research/<topic>/findings.md)
  Defect investigation   ->  project-debug     (reproduce -> hypothesize -> fix -> regression test)
  Pre-push review        ->  project-audit     (read-only security, PII, and control audit)
  Session transfer       ->  project-handoff   (updates shared/project-context.md)
```

## Choosing the Right Skill

- Start a brand-new codebase with `project-setup`. It calls `shared/scaffold-project.py` for `python-uv`, `typescript`, `go`, `rust`, `shell`, or `cpp-cmake`.
- Start work on an existing codebase with `project-adopt` before applying strict refactoring.
- Use `project-build` for multi-task milestone builds defined in `PLAN.md`.
- Use `project-update` for single features, bug fixes, or isolated tasks outside a full build loop.
- Use `project-maintain` whenever you want to validate repository health or check for dependency and security advisories.

## Deterministic Scaffolding (`scaffold-project.py`)

`project-setup` invokes `shared/scaffold-project.py` so every stack starts with identical standards, linters, tests, and `.gitignore` isolation.

```sh
python3 .standards/shared/scaffold-project.py --stack python-uv --name my-service
```

Supported `--stack` values are `python-uv`, `typescript`, `go`, `rust`, `shell`, and `cpp-cmake`.

## Mandatory Skill Output Contract

Every user-facing skill ends with a fixed, scannable four-part summary block. This contract ensures predictable output across local LLMs, Antigravity (`agy`), and CLI or IDE agents.

| Field | Required Content |
|---|---|
| `STATUS` | Clear outcome (`PASS`, `FAIL`, `BLOCKED`, or `READY`) with a one-line summary. |
| `SCOPE/FILES` | Exact files created, modified, or inspected during the skill run. |
| `GATE & HYGIENE` | Result of `run-gate.sh`, hygiene checks, and any `unavailable` warnings. |
| `NEXT STEP` | Single recommended follow-up action or user decision required to proceed. |

## Shared Rules Across All Skills

- Read `shared/standards-digest.md` before starting any task. Read `shared/project-standards.md` when detailed rules are required.
- Follow the [Completeness Mandate](completeness-mandate.md): resolve ambiguity upfront in `project-plan`, then ship complete, permanent, tested, and documented solutions with zero stubs (`RS105`, `PS114`).
- Run `shared/detect-stack.sh` to discover stack commands; do not guess tool invocations.
- Validate code changes exclusively through `project-maintain` and `shared/run-gate.sh`.
- Never execute mutating Git commands or write AI attribution trailers from any skill.
