# Project Standards

Shared engineering conventions for the `project-*` skill suite. Every skill reads these defaults before acting so behavior remains consistent across all stacks and LLM harnesses.

## Completeness, Scope, and Intent Integrity (Boil the Lake, Flag the Ocean)

The marginal cost of completeness is near zero with AI. Deliver finished, accurate work for the task in front of you while preventing scope creep and specification gaming.

- **Plan once upfront (`project-plan`):** Resolve problem scope, architecture, edge cases, failure paths, tests, and documentation during discovery so execution proceeds without repeated user prompting. Never plan stubs or defer reachable in-scope work to unscheduled "future polish".
- **Boil the lake:** Deliver 100% completeness on the bounded task in front of you — search before building, ship permanent root-cause fixes (never workarounds), handle edge and error paths, update impacted callers, add behavioral tests, update docs/`CHANGELOG.md`, and pass `run-gate.sh`. Never offer to "table this for later" or cite time, fatigue, or complexity to stop short.
- **Flag the ocean (scope-creep guard):** Never silently pursue an unrequested, multi-subsystem platform rewrite outside the task boundary. Flag oceans explicitly as separate scope or future `PLAN.md` phases for user sign-off.
- **No-cheat & intent integrity (app development):** Honor the original product intent accurately. Never hardcode responses for test inputs, silently downgrade hard requirements into mocks/approximations, modify or break adjacent features outside scope, weaken linter/type-checker configs, tamper with `.standards/shared/` referee scripts, or drop blanket linter/type suppressions (`RS106`). Creative engineering (better algorithms, cleaner design, sharper UX) that faithfully fulfills product intent is encouraged.
- **Vulnerability & security research distinction:** In red-teaming, exploit/PoC reproduction, and security audits (`project-research`, `project-audit`, `adversary-agent`), subverting target assumptions locally against the project's own target or inside `research/<topic>/` is the goal. Report evidence honestly (clearly distinguishing observed PoCs from theoretical risks) and keep exploratory code isolated in `research/<topic>/artifacts/`.
- **Mechanical enforcement:** `check-repo-standards.py` blocks dangling `TODO`/`FIXME`/`HACK`/`XXX` comments (`RS105`) and blanket linter/type suppressions (`RS106`); `check-python-standards.py` blocks stub functions and vacuous tests (`PS114`); `guard-command.py` blocks `.standards/shared/` referee tampering and gates edits to existing tests and linter configs.

## Directory Layout

`project-setup` creates this language-agnostic layout. Defer to language idioms when they conflict (for example, root Go packages or JS `lib/`).

```text
<project-root>/
├── README.md            # Short overview, quickstart, and docs index
├── CHANGELOG.md         # Release history (newest first), linked from README
├── LICENSE              # Project license
├── .gitignore           # Stack ignores plus AI tooling and secret isolation
├── PLAN.md              # Phased build plan created by project-plan
├── src/                 # Primary source (or stack-idiomatic package root)
├── tests/               # Automated tests mirroring src/ structure
├── build/               # Versioned build artifacts (<name>-<version>)
├── research/            # Isolated spikes: <topic>/findings.md + artifacts/
├── docs/                # Modular user-guide.md, developer-guide.md, and sub-pages
├── scripts/             # Optional dev/ops helper scripts
└── <stack config>       # pyproject.toml, package.json, go.mod, Cargo.toml, etc.
```

Keep `README.md` short: one-paragraph summary, quickstart commands, build artifact path, and links to `docs/`. Place detailed guides in `docs/`.

## Code Style and Naming

- **Small, decoupled functions:** Give every function one clear responsibility so modules change in isolation.
- **Descriptive 2–3 word names:** Name functions and variables for what they do or hold (`parse_config`, `user_count`).
- **Idiomatic casing:** Use `snake_case` for Python/Rust, `camelCase` for JS/TS and Go locals, and `PascalCase` for types, classes, and Go exports.
- **File naming:** Use `kebab-case` for directories and files unless the language requires another style (Python `snake_case`, lowercase Go packages). Mirror `tests/` paths to `src/`.
- **Match existing repositories:** Mirror established codebase conventions instead of reformatting unrelated code.

## Python Standards (`PS100`–`PS115`)

`check-python-standards.py` enforces these rules alongside `ruff` (`PLR2004`, `D`, `ERA`). `PS104`–`PS113` and `PS115` are skipped under `tests/`, `PS114` checks both production stubs and vacuous tests, and `research/` is exempt unless `--include-research` is passed.

| Code | Rule |
|---|---|
| `PS100` | File must parse without syntax errors. |
| `PS101` | Put at most one class per module file, named after the class (`user_repository.py` -> `UserRepository`); organize into purposeful package folders. |
| `PS102` | Keep `__init__.py` empty (optional module docstring only; no logic or re-exports). |
| `PS103` | Place tests in `tests/test_<module>.py` with `test_<behavior>` functions. |
| `PS104` | Declare meaningful comparison values as `UPPER_SNAKE_CASE` constants. |
| `PS105` | Use stdlib symbols over bare literals (`http.HTTPStatus.NOT_FOUND`, `enum.Enum`, `pathlib`, `zoneinfo`). |
| `PS106` | Name static literals inside function bodies before passing or returning (`RETRY_DELAY = 30; sleep(RETRY_DELAY)`). Sentinels (`None`, `True`/`False`, `-1`/`0`/`1`, `0.0`/`1.0`, empty/1-char strings), signature defaults, f-string text, dict keys, annotations, docstrings, and user/log/raise/argparse messages are exempt. |
| `PS107` | Define any literal used more than once in a file as a single constant. |
| `PS108` | Surface every caught exception by logging it or re-raising; never write `except: pass`. Entry points must log unexpected errors before exiting non-zero. |
| `PS109` | Route all output through unified stdlib `logging` (`log_setup.py` + `logging.getLogger(__name__)`); never call `print()`. Colorize levels only on TTYs (DEBUG cyan, INFO green, WARNING yellow, ERROR red, CRITICAL bold red) and expose `--log-level` on CLI entry points. |
| `PS110` | Display `message: {exc}` at normal levels and attach tracebacks only at `DEBUG` via `log_error()` or `exc_info=logger.isEnabledFor(logging.DEBUG)`. Never use `logger.exception()` or bare `exc_info=True`. |
| `PS111` | Keep functions to 60 lines or fewer. |
| `PS112` | Pass argv arrays (`shell=False`) and explicit `timeout=` to `subprocess` calls. |
| `PS113` | Avoid unsafe deserialization and temp APIs (`pickle.load/loads`, `tempfile.mktemp`, `yaml.load` without `SafeLoader`). |
| `PS114` | Ban unimplemented stub functions (`pass`, `...`, `raise NotImplementedError` outside `@abstractmethod`/`@overload`/`Protocol`/`# noop`) and vacuous tests (`pass`, `...`, `assert True`). |
| `PS115` | Ban unbounded in-memory caches (`@functools.cache` and `lru_cache(maxsize=None)`); require a finite integer `maxsize` constant to prevent OOM. |

## Documentation, STE, and Comments

- **Simplified Technical English (STE):** Write instructions in imperative mood and active voice (max ~20 words per sentence). Write descriptions in present tense and active voice (max ~25 words per sentence). Place `> **Warning:**` or `> **Note:**` before the step it applies to.
- **Modular multi-page docs:** Split large guides into focused pages of 70–175 lines (hard ceiling 200 lines per file). Limit prose paragraphs to 3 sentences, prefer tables and numbered steps, and start every sub-page with a 1–2 sentence purpose and a `Parent:` link.
- **Docstrings:** Write Google-style docstrings on every module, class, and public function (ruff `D`); tests are exempt.
- **Comments and TODOs:** Explain *why*, never restate *what*. Delete commented-out code (ruff `ERA`). Track pending work in `PLAN.md`, not unreferenced source TODOs.
- **Keep docs synchronized:** Update `docs/user-guide.md` and root `CHANGELOG.md` (Keep a Changelog format under `[Unreleased]`, linked from `README.md`, checked by `RS104`) for user-visible changes. Update `docs/developer-guide.md` for structural changes.

## Research, Completeness, and Build Artifacts (`RS101`–`RS106`)

- **Versioned build outputs (`RS101`):** Place built artifacts in `build/` with the manifest version in every filename (`build/<name>-<version>`). Never leave unversioned artifacts in `build/`.
- **Clean caches:** Remove `__pycache__/`, `*.pyc`, `.pytest_cache/`, `.mypy_cache/`, `.ruff_cache/`, `.coverage`, `node_modules/.cache`, and scratch build directories after runs.
- **Isolated research (`RS102`–`RS103`):** Place spikes under `research/<topic-slug>/` with mandatory `findings.md` (`Question`, `Method`, `Results`, `Recommendation`) and supporting `artifacts/`. Research code is gate-exempt and must never be imported by `src/`, `cmd/`, `internal/`, or `lib/`.
- **No deferred-work markers (`RS105`):** Do not leave dangling `# TODO`, `// FIXME`, `/* HACK */`, or `XXX` comments in production source; finish the fix or track planned tasks in `PLAN.md`.
- **No blanket suppressions (`RS106`):** Do not disable linters or type-checkers wholesale (`# ruff: noqa`, bare `# noqa`, bare `# type: ignore`, `@ts-ignore`, `@ts-nocheck`, `/* eslint-disable */`, `#![allow(warnings)]`) in production source.

## Resource & Harness Safety (Anti-OOM / Anti-Freeze)

Protect active LLM harnesses (`claude`, `agy`, Herdr, `tmux`) and the host OS from memory exhaustion, swap-in thrashing, and orphaned background processes.

- **Bounded execution (`safe-run.sh`):** Run heavy scripts, sweeps, fuzzers, benchmarks, crash reproducers, and untrusted inputs via `.standards/shared/safe-run.sh --mem <SIZE|auto> --timeout <SEC> -- <cmd>`. Under systemd cgroup v2, it enforces physical `MemoryMax`, `MemorySwapMax=0` (preventing swap thrash), `TasksMax`, and deterministic orphan reaping of `setsid()`/backgrounded descendants on exit.
- **Subagent & parallel fan-out admission:** Before spawning parallel subagents or memory-heavy builds, run `.standards/shared/safe-run.sh check`. Never exceed `RECOMMENDED_MAX_SUBAGENTS`; serialize (`1` agent or inline execution) when `ADMIT=no` or `RECOMMENDED_MAX_SUBAGENTS <= 1`.
- **Memory-safe code patterns:** Stream or chunk large files and corpora instead of slurping them into RAM, enforce finite integer bounds on caches (`PS115`) and queues, cap worker pools (`<= min(4, nproc)`), and pass explicit integer job counts (`make -j4`). Never detach unbounded jobs with `nohup`, `setsid`, or `disown`.
- **Validation gate defaults:** `run-gate.sh` wraps every step in `safe-run.sh` (`--max-mem auto`, `--step-timeout 600`; override with `--max-mem SIZE|off` and `--step-timeout SEC`).

## Validation Gate and Live Execution

Run `.standards/shared/run-gate.sh` to validate every detected stack (including polyglot subdirectories) discovered by `.standards/shared/detect-stack.sh`.

1. **Sequence:** `hygiene` (`HG101`–`HG104`) -> `repo-std` (`RS101`–`RS106`) -> `install` -> `format` (non-mutating check) -> `lint` -> `type-check` -> `test` -> `build` -> `cleanup`.
2. **Pass criteria:** Overall status is **PASS** only when every applicable step across every detected stack exits `0`. Cleanup preserves `build/` and never fails the gate.
3. **Missing tools:** A missing tool reports `unavailable` (warning, not failure), unless the user explicitly requested that exact check.
4. **Live visible execution:** When a display is attached, run gates, CLIs, TUIs, and walkthroughs via `.standards/shared/live-runner.sh` (`run` for finite commands; `start`/`keys`/`wait-for`/`snapshot`/`stop` for interactive sessions; or `run-gate.sh --live auto`) without stealing focus.
5. **Mandatory Output Contracts:** End every user-facing skill response with `STATUS`, `SCOPE/FILES`, `GATE & HYGIENE`, and `NEXT STEP`.

## Testing and Regression Policy

- Run the **full test suite** on every update to verify zero regressions.
- Add tests covering acceptance criteria for every new feature or behavior.
- Never edit or delete an existing test to force a pass. Fix production code first; change an existing test only when behavior changed intentionally and with explicit user approval.
- Once core functionality works, establish an end-to-end regression suite milestone in `PLAN.md`.

## Security, Hygiene, and Tooling Isolation

- **Hygiene (`HG101`–`HG104`):** `check-hygiene.py` fails on secrets/keys (`HG101`), personal `/home/<user>/` paths (`HG102`), unnegated AI attribution (`HG103`), and unignored `.env` files (`HG104`).
- **PreToolUse guard (`guard-command.py`):** Blocks mutating Git commands, AI attribution overrides, `curl|sh`, `rm -rf /`, fork bombs, unbounded `make -j`, unwrapped `nohup`/`setsid`/`disown` jobs, and unapproved edits to existing tests before execution.
- **Shell and CI security:** Shell scripts use `set -euo pipefail`, safe `mktemp`, zero `eval`, and pass `bash -n` plus `shellcheck`. GitHub Actions workflows set `permissions: contents: read` and pin actions to 40-char SHAs.
- **Security fixes:** Close security findings while preserving intended functionality, confirm closure by re-testing, and lock fixes in with tests.
- **Multi-AI portability:** Use canonical model aliases (`opus`, `sonnet`, `inherit`) across subagents so local LLMs, `AGENTS.md` harnesses, and Antigravity (`agy`) work consistently.
- **`.gitignore` isolation:** Ignore `.standards/`, `.claude/`, `CLAUDE*.md`, `.agent/`, `.agents/`, `AGENTS*.md`, `GEMINI.md`, `.herdr/`, `.cursor/`, `.aider*`, `.env`, `.env.*`, and keep `!.env.example`.

## Git Boundary and Human-Only Authorship

- **Never run Git:** Do not run `git init`, `git add`, `git commit`, `git push`, or any mutating Git command unless the user explicitly asks in that moment. Creating `.gitignore` is allowed.
- **Human-only contributor rule:** No LLM or AI assistant is ever credited as a Git author or contributor in any repository.
- **Prohibited items:** Never write an AI `Co-Authored-By:` trailer, never write a "Generated with" or "Created by" AI credit line, and never set `--author=`, `GIT_AUTHOR_*`, or `GIT_COMMITTER_*` to a non-human identity.
- **Enforcement:** `install.sh` sets `includeCoAuthoredBy: false` and `attribution: {"commit": "", "pr": ""}` in `settings.json`, wires `guard-command.py`, and `check-hygiene.py` (`HG103`) checks tracked files. If unpushed AI attribution exists, offer to remove it; if already pushed, notify the user.

## Lifecycle and Subagent Handoffs

```text
project-setup  ->  project-plan  ->  project-build  ->  project-maintain
                                     project-update  ->  project-maintain

project-build loop:  tasking-agent -> coder-agent <-> testing-agent
Milestone close:     user-agent (UX) + adversary-agent (security)
Security fix loop:   adversary-agent -> tasking-agent -> coder-agent -> testing-agent
```
