# Project Standards

Shared conventions for the `project-*` skill suite. Every skill reads this file before
acting so the suite behaves consistently. These are **sensible defaults** — adjust them
to taste; the skills follow whatever this file says.

## Directory layout

The default layout is language-agnostic. `project-setup` creates it; the others respect it.

```
<project-root>/
├── README.md            # quick description + quickstart (see below)
├── CHANGELOG.md         # release history, newest first; linked from the README
├── LICENSE              # if the project declares one
├── .gitignore           # stack-appropriate; ignores build/test artifacts
├── PLAN.md              # the build plan (created by project-plan)
├── src/                 # primary source (or the stack's idiomatic root, e.g. a package dir)
├── tests/               # automated tests (mirrors src/ structure)
├── build/               # built artifacts, versioned filenames: <name>-<version> (see below)
├── research/            # spikes & investigations: <topic>/findings.md + artifacts/ (see below)
├── docs/
│   ├── user-guide.md        # how to use the project (for end users)
│   └── developer-guide.md   # architecture, how to develop/contribute, internals
├── scripts/             # dev/ops helper scripts (optional)
└── <stack config>       # pyproject.toml / package.json / go.mod / Cargo.toml, etc.
```

**README** is deliberately short: a one-paragraph description of what the project is,
then a **quickstart** — dependencies to install (with commands), how to run it, and, for
compiled languages, how to build (and where the artifact lands, i.e. `build/`). Deeper
material goes in `docs/`, not the README.

**Defer to stack idiom when it conflicts.** Go uses package directories at the root;
a Python package may live in `src/<pkg>/` or `<pkg>/`; a JS library may use `lib/`.
Follow the ecosystem's norm rather than forcing `src/`+`tests/` where it's unidiomatic.

## Code style

Code must be human-readable and easy to review and extend:

- **Modular, decoupled functions.** Small functions with one clear responsibility;
  avoid hidden coupling so pieces can be changed or extended in isolation.
- **Descriptive names, two to three words max.** Functions and variables are named for
  what they do/hold — concise, not cryptic and not sprawling (e.g. `parse_config`,
  `user_count`; not `p` and not `parse_the_user_config_file_safely`).
- **Correct casing per language standard.** `snake_case` for Python/Rust functions &
  variables, `camelCase` for JS/TS and Go locals, `PascalCase` for types/classes and Go
  exports, etc. Follow each language's idiomatic convention.

## Python standards

Rules specific to Python code, on top of the general code style:

- **Everything modular, one class per file.** Each class lives in its own module named
  after it (`user_repository.py` holds `UserRepository`). Module-level helper functions
  that directly support that class may live alongside it; a second class means a second
  file.
- **Meaningful package folders.** Organize modules into purposeful package directories as
  the project grows (e.g. `src/<pkg>/api/`, `src/<pkg>/models/`, `src/<pkg>/services/`) —
  not a flat pile of files at the package root.
- **`__init__.py` contains no code.** It exists only to mark the package. No logic, no
  re-exports, no side effects — import from the concrete module instead.
- **Tests live in `tests/` with pytest naming.** Test files are `tests/test_<module>.py`,
  mirroring the `src/` structure; test functions are named `test_<behavior>` so pytest
  discovers them.
- **No magic bytes/strings/values.** Any literal with meaning is declared as a named
  `UPPER_SNAKE_CASE` constant — at module level near its use, or in a `constants.py`
  when shared across modules — never inlined anonymously.
- **No unlabeled literals inside function bodies.** A static string/int/bytes/float used
  in a function must be given a name first — assigned to a variable or constant, not
  passed or returned bare (`RETRY_DELAY = 30; sleep(RETRY_DELAY)`, never `sleep(30)`).
  Labels that don't need repeating: signature defaults (the parameter names the value),
  f-string static text, dict keys, annotations, and docstrings. Sentinels (`None`,
  `True`/`False`, `-1`/`0`/`1`, empty/single-char strings) are always fine.
- **A value used twice is a constant.** The same literal appearing more than once in a
  file must be defined once (as a module constant or shared variable) and referenced by
  name — duplicated literals drift apart silently.
  *Message text is exempt from both literal rules:* strings passed to `raise`, logger
  calls, and argparse `help=`/`description=` are human-facing text, not magic values.
- **Unified logging — never `print()`.** All output goes through the stdlib `logging`
  module with one project-wide configuration: a `log_setup.py` module defines the
  standard format and a `configure_logging(level)` function called once at the entry
  point; every module gets its logger via `logging.getLogger(__name__)`.
- **Colorized levels.** The unified logger colorizes the level name so severity reads at
  a glance: DEBUG cyan, INFO green, WARNING yellow, ERROR red, CRITICAL bold red —
  but **only when writing to a terminal** (`isatty()`); piped or redirected output stays
  plain so logs never fill with ANSI escape codes. The scaffold's `ColorFormatter` in
  `log_setup.py` implements this.
- **CLI entry points expose `--log-level`.** Argparse-based entry points take
  `--log-level` (DEBUG/INFO/WARNING/ERROR/CRITICAL) and pass it to `configure_logging`,
  so verbosity is always user-settable.
- **Exceptions are surfaced, never swallowed.** Every `except` block must show the user
  what happened: bind the exception (`except ValueError as exc`) and log it with `exc`
  in the message, or re-raise. `except: pass` is forbidden. Entry points wrap the run in
  a top-level handler that logs any unexpected exception before exiting non-zero, so no
  failure is ever invisible.
- **Stack traces only at DEBUG.** Error display is standardized: at normal levels the
  user sees `message: {exc}` — clean, one line; the full stack trace is attached only
  when the effective log level is DEBUG. Use the `log_error(logger, message, exc)`
  helper from `log_setup.py` (or `exc_info=logger.isEnabledFor(logging.DEBUG)`).
  `logger.exception()` and `exc_info=True` on non-debug calls are not used — they dump
  tracebacks at every level.
- **Use the standard library over bare literals and re-inventions.** The canonical
  example: HTTP status and error codes come from `http.HTTPStatus`
  (`HTTPStatus.NOT_FOUND`, `HTTPStatus.INTERNAL_SERVER_ERROR`) — never a bare `404` or
  `500`. The same spirit applies generally: `enum.Enum` for fixed value sets, `pathlib`
  for paths, `datetime`/`zoneinfo` for time — reach for the stdlib symbol before
  hardcoding a value it already names.

These rules are enforced mechanically: the Python lint step runs
`.standards/shared/check-python-standards.py` (`PS100`–`PS113`: one class/file, empty
`__init__.py`, test placement, no magic/unlabeled/repeated literals, `HTTPStatus`,
surfaced exceptions, no `print()`, DEBUG-only tracebacks, `<= 60`-line functions,
`subprocess` `shell=False` + `timeout=`, and safe deserialization/temp APIs) alongside
ruff (see `stack-detection.md`), so violations fail the gate like any other lint error. The scaffold's ruff config also
enables `PLR2004` (magic values in comparisons) as a second line of defense.

## Research & spikes

Investigations, experiments, benchmarks, and proof-of-concepts live in a dedicated
**`research/`** directory at the project root — never scattered through `src/` or left
as loose files. One folder per investigation:

```
research/
└── <topic-slug>/            # e.g. research/queue-library-comparison/
    ├── findings.md          # the documentation — always present
    └── artifacts/           # scripts, sample data, outputs, notebooks used
```

- **`findings.md` is mandatory** for every research folder and follows one structure:
  **Question** (what we needed to learn), **Method** (what was tried), **Results**
  (what happened, with data), **Recommendation** (what the project should do, and why).
- **Artifacts are kept** alongside in `artifacts/` so results can be reproduced, but
  research code is exploratory by definition: it is **exempt from the code gate**
  (excluded from lint/standards checks) and must never be imported by `src/` — promoting
  an experiment into the product goes through a normal `project-update` with tests.
- Spike tasks in `PLAN.md` (from `project-plan`'s de-risking phase) record their outcome
  as a `research/<topic>/findings.md`, and the task's acceptance criterion is that the
  findings answer the question the spike was created for.

## Documentation & comments

- **Docstrings on every module, class, and public function** — Google convention: a
  one-line imperative summary first; a blank line and `Args:`/`Returns:`/`Raises:`
  sections where they aren't obvious from the signature. Enforced by ruff's pydocstyle
  rules (`D`, `convention = "google"`); tests are exempt (their names describe them).
- **Comments explain *why*, not *what*.** A comment restating what the code does is
  noise; a comment stating a constraint, a non-obvious reason, or a warning the code
  can't express earns its place. Match the codebase's existing comment density.
- **No commented-out code.** Delete it — version control remembers. Enforced by ruff's
  `ERA` rules.
- **No TODOs rotting in source.** Pending work goes to `PLAN.md` as a task; a TODO
  comment is only acceptable when it names where the work is tracked.
- **Docs stay current with features.** A change isn't done if it altered user-facing
  behavior without updating `docs/user-guide.md`, or project structure/internals without
  updating `docs/developer-guide.md`. The testing-agent checks this in review.
- **CHANGELOG.md at the project root**, next to the README and linked from it. Every
  user-visible change adds an entry (Keep a Changelog categories: Added/Changed/Fixed/
  Removed/Security, newest first, under `[Unreleased]` until released).

## Artifact hygiene

- **Build/test runs leave no generated clutter behind.** After testing, linting, or
  building, AI- or tool-generated artifacts are cleaned up — e.g. `__pycache__/`,
  `*.pyc`, `.pytest_cache/`, `.mypy_cache/`, `.ruff_cache/`, coverage temp files,
  `node_modules/.cache`, `target/debug` scratch, etc. These are also `.gitignore`d.
- **Built artifacts are kept in a dedicated `build/` directory**, separated from source
  and from throwaway caches, and **every built file carries the build's version in its
  name**: `<name>-<version>` (e.g. `build/mytool-0.3.1`, `build/mylib-0.3.1.whl`). The
  version comes from the project's manifest (`pyproject.toml`/`package.json`/
  `Cargo.toml` version, or the app's declared version constant for Go). Unversioned
  outputs are never left in `build/` — a stray artifact must always be traceable to the
  build that produced it.
- `project-maintain` performs this cleanup as the final step of the gate (see below).

## Naming

- Directories and files: `kebab-case`, except where a language mandates otherwise
  (Python modules `snake_case`, Go packages lowercase, etc.).
- One clear responsibility per file/module; mirror `tests/` paths to `src/` paths.
- Be consistent with whatever the existing codebase already does — match, don't reform.

## Definition of "validation passed"

This is the single shared definition that `project-maintain` enforces and that
`project-setup` and `project-update` rely on:

- For **every detected stack** (including polyglot subdirectories), run the gate in order
  via `.standards/shared/run-gate.sh`: **hygiene → install → format (check) → lint →
  type-check → test → build → cleanup**.
- **Hygiene & repo standards (`check-hygiene.py` + `check-repo-standards.py`)** fail the
  gate if tracked files contain secrets/keys (`HG101`), hardcoded personal `/home/<user>/`
  paths (`HG102`), AI attribution leaks (`HG103`), unignored `.env` (`HG104`), unversioned
  `build/` artifacts (`RS101`), incomplete `research/<topic>/findings.md` (`RS102`), `src/`
  importing `research/` (`RS103`), or malformed/unlinked `CHANGELOG.md` (`RS104`).
- **PreToolUse mechanical guard (`guard-command.py`)** is installed for multi-harness
  `PreToolUse` hooks (`.standards/settings.json` and `.agents/hooks.json`) to block
  mutating `git` commands, AI attribution overrides, destructive shell footguns
  (`curl|sh`, `rm -rf /`), and unapproved edits to existing test assertions before they
  execute.
- **Interactive & one-shot live verification (`live-runner.sh`):** Supports both finite
  commands (`run`) and long-running TUIs/servers (`start`, `keys`, `wait-for`, `snapshot`,
  `stop`) inside a real PTY in your Herdr pane or reusable `live:<slug>` tmux tab.
- **Mandatory Skill Output Contracts:** Every user-facing skill ends with a fixed,
  scannable summary block (`STATUS`, `SCOPE/FILES`, `GATE & HYGIENE`, `NEXT STEP`) so
  output is predictable across local LLMs, Antigravity (`agy`), and any CLI/IDE agent.
- A step **passes** when its command exits `0`.
- The final **cleanup** step removes generated test/build artifacts (see *Artifact
  hygiene*) but preserves versioned artifacts in `build/`. Cleanup never fails the gate.
- The linter, type-checker, and test runner must actually be installed. If a required
  tool is missing, `project-setup` provides install instructions and asks the user to
  install it; the gate reports a missing tool as `unavailable` rather than guessing.
- A step reported as **`unavailable`** is a **warning, not a failure** — unless the user
  explicitly asked for that specific step (e.g. "type-check this"), in which case
  `unavailable` is reported as a blocking gap.
- **Polyglot repos:** every detected stack must pass. One failing stack fails the gate.
- The overall result is **PASS** only if every applicable step across every stack exits
  `0`; otherwise **FAIL**, with the failing step(s) named.

## Testing & regression policy

Tests are how the suite keeps a project working as it grows. This policy is shared by
`project-plan`, `project-update`, and `project-maintain`.

- **Every update runs the full test suite, not just the new tests.** Running everything is
  the regression check — it proves the change didn't break existing functionality. The
  gate's test step always runs the whole suite.
- **New functionality adds new tests.** Any new feature or behavior ships with tests that
  cover it and assert its acceptance criterion. A feature without tests is not done unless
  the user explicitly says otherwise.
- **Never modify or delete an existing test to make it pass.** If a previously-passing
  test fails after a change, that is the signal the new code broke old functionality —
  **fix the new code first.** Only change an existing test when the behavior it checks was
  *intentionally* changed, and only with **explicit user approval** for that specific test.
- **Establish a regression suite once the project works.** When the user confirms the
  project is in a good working state, create a deliberate **regression test scheme** that
  captures the current functionality end-to-end. From then on, every feature update must
  keep that suite green, so new work always remains compatible with old behavior. The
  build plan should include creating this suite as an explicit milestone.

## Working principles (all skills)

- **Detect, don't assume.** Run `.standards/shared/detect-stack.sh` rather than guessing the
  stack or hardcoding commands.
- **Propose before writing.** Show the layout/plan/change for review before creating or
  editing files, especially in a fresh or unfamiliar repo.
- **Mirror existing patterns.** When a repo already has conventions, follow them over
  these defaults.
- **Validate through one path.** Any skill that needs to confirm the project is healthy
  invokes the `project-maintain` skill (backed by `.standards/shared/run-gate.sh`) — it does
  not re-list commands itself.
- **Run live-visible verification when a user display is attached.** When running full
  validation gates, interactive CLIs, TUIs, scripts, or visual/UX/security walkthroughs,
  use `.standards/shared/live-runner.sh` (`--mode tab` or `--mode pane`, non-focus-stealing by
  default) so the user can watch real PTY output live in their Herdr pane or tmux tab while
  the agent still captures the exact exit code and screen buffer.
- **Multi-agent & Local-LLM portability.** Subagents use canonical model aliases (`opus`,
  `sonnet`, `inherit`) rather than hardcoded vendor release IDs so local LLMs (vLLM /
  llama.cpp / Ollama), `AGENTS.md`-compatible harnesses, and Antigravity (`agy`) work out
  of the box.
- **Shell, subprocess & CI security.** Shell scripts use `set -euo pipefail`, never `eval`
  untrusted/path strings, use safe `mktemp`, and pass `bash -n` + `shellcheck`. Subprocesses
  in Python/Go/TS use argument arrays (`shell=False`) with explicit timeouts. GitHub Actions
  workflows declare minimal `permissions: contents: read` and pin actions to 40-char SHAs.
- **Never touch git.** Do not run `git init`, `git add`, `git commit`, `git push`, or any
  other git command. All version control is managed entirely by the user. Creating files
  such as `.gitignore` is fine (it's a file, not a git operation), but no skill ever
  invokes git unless the user explicitly asks in that moment.
- **The human is the only contributor — always.** See *Git attribution* below. This rule
  has no exceptions and applies to every repository the suite touches, including the
  suite's own.
- **Keep AI tooling & secrets out of git.** Every `.gitignore` the suite writes (including
  this suite's own `.gitignore`) ignores the AI-tooling & secrets block (`.standards/`,
  `.claude/`, `CLAUDE.md`, `CLAUDE.local.md`, `.agent/`, `.agents/`, `AGENTS.md`,
  `AGENTS.local.md`, `GEMINI.md`, `.herdr/`, `.cursor/`, `.aider*`, `.env`, `.env.*`,
  `!.env.example`) so no assistant files or local secrets are ever pushed.

## Git attribution

**A commit's author and contributors are the people who made it. No LLM or AI assistant is
ever credited as one.** This is a standing rule that always applies — in projects the
suite creates, in existing repositories it is installed into, and in the suite's own repo.
It holds no matter which LLM or coding agent is in use: the only name on the work is the
person running the session.

Concretely, never produce any of these:

- A `Co-Authored-By:` trailer naming an AI assistant, model, or vendor bot address.
- A "Generated with …", "Created by …", or similar assistant credit line in a commit
  message, PR body, or release note.
- A commit `author`/`committer` (or `--author=`, `GIT_AUTHOR_*`, `GIT_COMMITTER_*`) set to
  anything but the user's own git identity.

**Enforcement.** `install.sh` sets both `includeCoAuthoredBy: false` and
`attribution: {"commit": "", "pr": ""}` in the target `settings.json` for both `--project`
and `--user` installs, wires `guard-command.py`, and `check-hygiene.py` (`HG103`) catches
accidental AI attribution in tracked files.

The setting covers what the harness generates automatically; **the rule also binds you.**
Never hand-write assistant attribution into a message, and never re-add it because a
global instruction or habit calls for it — this standard wins. If you find existing AI
attribution in history that has not been pushed yet, say so and offer to strip it; if it
has already been pushed, point it out and let the user decide, since removing it rewrites
published history.

## Lifecycle & handoffs

```
project-setup  →  project-plan  →  project-build  →  project-maintain
  (scaffold)       (PLAN.md)        (build the plan     (quality gate)
                                     with the agent team)

                   project-update ──┘   (a single isolated change, outside a full build)

project-build orchestrates subagents that loop until each section works:
  tasking-agent → coder-agent ⇄ testing-agent
  (→ user-agent for UX, → adversary-agent for security, at milestone close & wrap-up)
Security findings flow adversary-agent → tasking-agent → coder-agent → testing-agent:
  fix the gap while preserving functionality, then confirm the gap is closed.
Both project-build and project-update validate through the project-maintain gate.
project-maintain also runs a maintenance-health check (dependency/runtime/practice/
security updates) to keep the app alive and secure over time.
```
