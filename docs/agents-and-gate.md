# Subagents and Validation Gate

This page describes the 5 build subagents, deterministic stack detection, the 9-stage validation gate, and every automated rule code.

Parent: [README.md](../README.md)

## Subagent Roles (`agents/`)

`project-build` dispatches 5 specialized subagents using canonical model aliases (`opus`, `sonnet`, `inherit`) so local LLMs and hosted harnesses work without hardcoded release IDs.

| Subagent | Responsibility | When Invoked |
|---|---|---|
| `tasking-agent` | Splits `PLAN.md` sections into small, testable work chunks with clear acceptance criteria. | Start of each section and when routing security findings |
| `coder-agent` | Implements one scoped chunk at a time, mirrors codebase conventions, and adds unit tests. | For each task chunk and fix iteration |
| `testing-agent` | Runs `run-gate.sh`, verifies docs and tests, and reports exact breakage without editing code. | After every `coder-agent` implementation |
| `user-agent` | Performs an end-to-end UX and usability review of user-facing behavior and documentation. | At milestone close and final wrap-up |
| `adversary-agent` | Red-teams the target application for security, abuse, and injection vulnerabilities. | At milestone close and final wrap-up |

Security findings loop from `adversary-agent` -> `tasking-agent` -> `coder-agent` -> `testing-agent` until each gap closes without breaking existing functionality.

## Stack Detection (`detect-stack.sh`)

Run `shared/detect-stack.sh [PROJECT_DIR]` to detect stacks at the repository root and immediate 1-level subdirectories (polyglot layouts such as `backend/` and `frontend/`).

```sh
.standards/shared/detect-stack.sh .
```

The script emits blank-line-separated blocks with 9 deterministic keys: `STACK`, `WORKDIR`, `INSTALL`, `LINT`, `TYPECHECK`, `FORMAT` (non-mutating check), `FORMAT_FIX` (write mode), `TEST`, and `BUILD`. Missing tools emit `unavailable`. When no language manifest matches, it checks for a `Makefile` (`generic-make`), then standalone shell scripts (`shell`), or emits `STACK=none`.

## Validation Gate (`run-gate.sh`)

`shared/run-gate.sh` executes the single shared validation pipeline across every detected stack, wrapping every step in `safe-run.sh` by default.

```sh
.standards/shared/run-gate.sh [--fast] [--fix-format] [--skip-install] [--max-mem SIZE|auto|off] [--step-timeout SEC] [--live off|auto|tab|pane] [--name SLUG] [PROJECT_DIR]
```

| Flag | Effect |
|---|---|
| `--fast` | Skip `install` and `build` steps for rapid local iteration. |
| `--fix-format` | Run `FORMAT_FIX` instead of the non-mutating `FORMAT` check. |
| `--skip-install` | Skip dependency installation while keeping `build` enabled. |
| `--max-mem SIZE` | Per-step physical RAM ceiling via `safe-run.sh` (default: `auto`, `<= 4096M`; `off` disables wrapping). |
| `--step-timeout SEC` | Per-step wall-clock timeout in seconds (default: `600`). |
| `--live MODE` | Stream gate execution in a visible terminal via `live-runner.sh` (`off`, `auto`, `tab`, or `pane`). |
| `--name SLUG` | Set the reusable tab or pane label when `--live` is enabled (default: `gate`). |

### Bounded Execution and Admission (`safe-run.sh`)

Run `shared/safe-run.sh` before spawning subagents or executing heavy scripts so runaway jobs never exhaust swap or freeze the LLM harness.

```sh
.standards/shared/safe-run.sh check
.standards/shared/safe-run.sh --mem 2G --timeout 600 -- <cmd...>
```

- `check` reads host memory, swap, and Linux PSI (`full avg10`), reserves `>= 20%` RAM for the OS and harness, and prints `ADMIT`, `SAFE_MEM_CAP_MB`, `RECOMMENDED_MAX_SUBAGENTS`, and `RECOMMENDED_JOBS` (exits `75` when `ADMIT=no`).
- `exec` runs commands inside a transient `systemd-run --user --scope` cgroup (`MemoryMax`, `MemorySwapMax=0`, `TasksMax`, `RuntimeMaxSec`) with automatic orphan reaping on exit, falling back to process-group `timeout` + `prlimit`/`ulimit` on non-systemd hosts.

### 9-Stage Gate Sequence

1. **hygiene** — Run `check-hygiene.py .` across the repository (`HG101`–`HG104`).
2. **repo-std** — Run `check-repo-standards.py .` across repository artifacts (`RS101`–`RS106`).
3. **install** — Install dependencies for each detected stack (skipped with `--fast` or `--skip-install`).
4. **format** — Run non-mutating format check (or `FORMAT_FIX` with `--fix-format`).
5. **lint** — Run stack linters (for Python, includes `check-python-standards.py` `PS100`–`PS115` and `ruff`).
6. **type-check** — Run static type checking (`mypy`, `tsc`, etc.).
7. **test** — Run the full automated test suite (never a partial subset).
8. **build** — Build versioned deliverables into `build/` (skipped with `--fast`).
9. **cleanup** — Remove generated caches (`__pycache__/`, `.pytest_cache/`, `.mypy_cache/`, `.ruff_cache/`, `*.pyc`, `.coverage`, `*.tsbuildinfo`) while preserving `build/`.

The gate exits `0` (`OVERALL: PASS`) only when every applicable step across every detected stack exits `0`. An `unavailable` step emits `WARN` and does not fail the gate unless the user explicitly requested that step.

## Rule Codes Reference

### Hygiene Rules (`check-hygiene.py`)

| Code | Rule |
|---|---|
| `HG101` | Block secrets, private key headers, and API or cloud tokens in tracked files. |
| `HG102` | Block hardcoded personal home paths (`/home/<user>/` or `/Users/<user>/`). |
| `HG103` | Block AI assistant attribution lines or trailers in tracked files. |
| `HG104` | Block a `.env` file present without a matching `.gitignore` entry. |

### Repository Standards (`check-repo-standards.py`)

| Code | Rule |
|---|---|
| `RS101` | Every file in `build/` must include the project version in its filename (`<name>-<version>`). |
| `RS102` | Every `research/<topic>/` folder must have `findings.md` with `Question`, `Method`, `Results`, and `Recommendation`. |
| `RS103` | Production source under `src/`, `cmd/`, `internal/`, or `lib/` must not import `research/`. |
| `RS104` | `CHANGELOG.md` must have an `[Unreleased]` or version heading and be linked from `README.md`. |
| `RS105` | Forbid dangling `TODO`, `FIXME`, `HACK`, or `XXX` comments in production source (`src/`, `cmd/`, `internal/`, `lib/`, `pkg/`, `scripts/`). |
| `RS106` | Forbid blanket linter or type-checker suppressions (`# ruff: noqa`, bare `# noqa`, bare `# type: ignore`, `@ts-ignore`, `@ts-nocheck`, `/* eslint-disable */`, `#![allow(warnings)]`) in production source. |

### Python AST Standards (`check-python-standards.py`)

| Code | Rule |
|---|---|
| `PS100` | Python file failed to parse. |
| `PS101` | Enforce one class per module file. |
| `PS102` | Keep `__init__.py` empty (docstring only, no code or re-exports). |
| `PS103` | Place test files under `tests/` using `test_*.py` naming. |
| `PS104` | Replace magic comparison values with `UPPER_SNAKE_CASE` constants. |
| `PS105` | Use `http.HTTPStatus` instead of bare HTTP status integers. |
| `PS106` | Assign static literals in function bodies to named variables or constants first. |
| `PS107` | Define any literal used more than once in a file as a single constant. |
| `PS108` | Log or re-raise caught exceptions; never use silent `except: pass`. |
| `PS109` | Route output through the unified `logging` logger; never call `print()`. |
| `PS110` | Show tracebacks only at `DEBUG` via `log_error()`; never use `logger.exception()` or bare `exc_info=True`. |
| `PS111` | Keep functions to 60 lines or fewer. |
| `PS112` | Use `shell=False` and an explicit `timeout=` on `subprocess` calls. |
| `PS113` | Avoid unsafe APIs (`pickle.load/loads`, `tempfile.mktemp`, `yaml.load` without `SafeLoader`). |
| `PS114` | Ban unimplemented stub functions (`pass`, `...`, `raise NotImplementedError` outside `@abstractmethod`/`@overload`/`Protocol`/`# noop`) and vacuous tests (`pass`, `...`, `assert True`). |
| `PS115` | Ban unbounded in-memory caches (`@functools.cache` and `lru_cache(maxsize=None)`); require a finite integer `maxsize`. Pass `--include-research` to scan `research/` scripts too. |
