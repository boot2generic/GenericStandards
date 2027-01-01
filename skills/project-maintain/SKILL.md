---
name: project-maintain
description: >-
  Run the project's standard quality gate (install, format, lint, type-check, full test
  suite/regression, build, cleanup) AND a maintenance-health check (outdated dependencies,
  security advisories, runtime/toolchain updates, deprecated coding practices) — language-
  agnostic, auto-detecting the stack. Triggers: "run the tests", "lint this", "type-check",
  "validate", "is this green", "run the checks", "make sure nothing's broken", "verify
  before commit", "regression test", "check for updates", "are deps outdated", "security
  audit", "what maintenance is needed", "keep the app secure". Detects Python/JS-TS/Go/Rust
  or a Makefile fallback and reports pass/fail plus recommended maintenance. This is the
  validation step the other skills call. For scaffolding use project-setup; for changes use
  project-update/project-build.
allowed-tools: Bash, Read, Glob, Grep
---

# Project Maintain

Run the project's standard quality gate and report a clear pass/fail. This skill is the
**single owner of the validation sequence** — `project-setup` and `project-update` call it
rather than re-listing commands, so validation behaves identically everywhere.

## Before you start

1. Read `.standards/shared/standards-digest.md` — the "validation passed" definition,
   Testing & regression policy, and hygiene rules in condensed form. Consult the full
   `.standards/shared/project-standards.md` only if you need detail.
2. Run `.standards/shared/detect-stack.sh` in the project directory. It prints one command
   block per detected stack. Read `.standards/shared/stack-detection.md` if you hit an edge
   case (polyglot, missing tool, Makefile fallback).

## The gate

Run the deterministic gate script directly rather than hand-rolling commands:

```sh
# Standard full gate (headless; each step bounded via safe-run.sh --max-mem auto)
.standards/shared/run-gate.sh

# Override per-step memory or timeout caps (use --max-mem off only if required)
.standards/shared/run-gate.sh --max-mem 2G --step-timeout 300

# Live visible gate in your active Herdr pane or tmux tab (non-focus-stealing)
.standards/shared/run-gate.sh --live auto    # or --live tab | --live pane

# Fix formatting when explicitly asked by the user
.standards/shared/run-gate.sh --fix-format
```

`run-gate.sh` executes the full sequence in order across **every detected stack**
(including polyglot subdirectories from `detect-stack.sh`), wrapping each step in
`safe-run.sh` (`MemoryMax`, `MemorySwapMax=0`, `TasksMax`, and orphan reaping):

0. **Hygiene** — run `.standards/shared/check-hygiene.py` (blocks leaked secrets/keys,
   hardcoded personal `/home/<user>/` paths, AI attribution leaks, and unignored `.env`).
1. **Install** — sync/install dependencies (`INSTALL`).
2. **Format** — non-mutating check (`FORMAT`, e.g. `ruff format --check .`, `gofmt -l .`).
   Only run write mode (`FORMAT_FIX` / `--fix-format`) when the user asked to *fix* formatting.
3. **Lint** — run the linter (`LINT`, including `check-python-standards.py` `PS100`–`PS115` on Python).
4. **Type-check** — run the type-checker (`TYPECHECK`).
5. **Test** — run the **entire test suite** (`TEST`). Always the whole suite, never a
   subset — running everything is the **regression check** that proves nothing else
   broke. If a regression suite has been established, it runs as part of this.
6. **Build** — build the project (`BUILD`). Outputs go to `build/`, every filename
   carrying the version (`<name>-<version>`, per the Artifact hygiene standard).
7. **Cleanup** — remove generated artifacts (see *Cleanup* below).

### Handling each step
- Run the command, capture output, classify the result: **pass** (exit 0), **fail**
  (non-zero exit), or **unavailable** (the command is `unavailable`, i.e. no tool/script
  applies).
- **`unavailable` → skip and warn**, not fail — unless the user explicitly asked for that
  specific step (e.g. "type-check this"), in which case report it as a blocking gap.
- A **failed test** means the code is broken. **Never edit or delete a test to make the
  gate pass** — that destroys the regression safety net. Report the failure; fixing code
  is `project-update`'s job, not this skill's.
- **Polyglot repos:** run the gate for each detected stack; all must pass.

## Cleanup

After the gate runs, remove generated test/build clutter so the working tree stays clean,
per the shared Artifact hygiene rule. Remove things like:

- `__pycache__/`, `*.pyc`, `.pytest_cache/`, `.mypy_cache/`, `.ruff_cache/`, `.coverage`,
  `htmlcov/`
- `node_modules/.cache`, `*.tsbuildinfo`, `coverage/`
- `*.test`, `*.out` scratch files

**Preserve** versioned artifacts in `build/`, everything under `research/`, and anything
tracked/intended as output. Cleanup
never fails the gate. When unsure whether a file is clutter or intended output, leave it
and note it rather than deleting.

## Maintenance-health check (keep the app alive and secure)

Beyond pass/fail, check what's needed to keep the project healthy over time. Run this when
the user asks about updates/security/maintenance, and offer it after a routine gate run.
Read `references/maintenance-checks.md` for the per-stack commands, then check:

- **Outdated dependencies** — what's behind and by how much (major vs. minor).
- **Security advisories** — known-vulnerable dependencies (audit tools per stack).
- **Runtime / toolchain** — language/runtime version vs. current stable; flag EOL or
  pinned-and-behind toolchains.
- **Coding-practice / deprecations** — deprecation warnings from the linter/type-checker
  and deprecated APIs/patterns still in use.

Tools that aren't installed are reported `unavailable` (skip-and-warn), like the gate.
**This step reports and recommends — it does not apply updates.** Applying an update is a
code change: route it through `project-update`/`project-build` so the full gate proves
nothing broke. Prioritize security advisories and EOL runtimes (high) over routine bumps.

## Report

End with a compact summary table per stack, then an overall verdict:

```
Stack: python-uv
  install     PASS    uv sync
  format      PASS    uv run ruff format .
  lint        FAIL    uv run ruff check .      (3 errors)
  type-check  PASS    uv run mypy .
  test        PASS    uv run pytest            (42 passed)
  build       PASS    uv build
  cleanup     done    removed __pycache__, .pytest_cache

OVERALL: FAIL — lint failed (python-uv). Fix the code and re-run.
```

Overall is **PASS** only if every applicable step across every detected stack exits 0;
otherwise **FAIL**, naming the failing step(s). `unavailable` steps are listed as warnings.

When a maintenance-health check ran, append a short section (this does not affect
PASS/FAIL — it's advisory):

```
MAINTENANCE:
  deps        2 outdated (1 major: requests 2.x→3.x)
  security    1 advisory — urllib3 < 2.2 (high); run pip-audit for detail
  runtime     requires-python 3.9 — 3.9 is near EOL, consider 3.12+
  practices   3 deprecation warnings (datetime.utcnow)
  → apply via project-update/project-build so the gate re-verifies.
```

This skill does not write feature code, does not modify tests, and does not run git.

## Output contract (mandatory final block)

End with the per-stack table above followed by:

```
OVERALL: PASS | FAIL (<failing steps>)
HYGIENE & REPO STD: hygiene=<PASS|FAIL> · repo-std=<PASS|FAIL>
LIVE VIEW: <live:gate tab/pane if --live was used, else headless>
MAINTENANCE ADVISORY: <high/medium items if checked, else "not run">
NEXT STEP: <fix failing step via project-update/project-debug, or proceed to project-release>
```
