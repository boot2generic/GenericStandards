# Standards Digest

Condensed must-follow rules for the `project-*` skills and build agents. This is the
default thing to read. Consult the full `project-standards.md` **only** when you need
detail on a specific rule.

- **Layout:** `src/` `tests/` `docs/{user-guide,developer-guide}.md` `build/` (built
  artifacts) `research/` (spikes); short `README` + quickstart. Defer to stack idiom
  when it conflicts.
- **Code style:** small decoupled functions, one responsibility each; **descriptive 2–3
  word names**; **language-correct casing**; mirror existing patterns; no unrelated edits.
- **Python:** modular — **one class per file**, organized into meaningful package
  folders; **`__init__.py` stays empty** (no code, no re-exports); tests in
  `tests/test_*.py` with `test_*` functions; magic bytes/strings/values become
  `UPPER_SNAKE_CASE` constants; **no unlabeled literals in function bodies** — name the
  value first (`RETRY_DELAY = 30; sleep(RETRY_DELAY)`, never `sleep(30)`); a literal
  used twice in a file becomes a single constant (message text in `raise`/logger/argparse
  calls is exempt); use stdlib symbols over bare literals (e.g.
  `http.HTTPStatus.NOT_FOUND`, never `404`); **all output via the unified logger**
  (`log_setup.py` + `logging.getLogger(__name__)`, never `print()`) with **colorized
  levels on terminals** (DEBUG cyan / INFO green / WARNING yellow / ERROR red / CRITICAL
  bold red; plain when piped); entry points expose argparse `--log-level`; **every `except` logs the caught error or re-raises** — no
  silent swallowing, and entry points log unexpected exceptions before exiting non-zero;
  error display via `log_error()`: the user sees `message: {exc}` at normal levels, the
  **full stack trace only at DEBUG** — never `logger.exception()`/bare `exc_info=True`.
- **Docs & comments:** **Google-style docstrings** on every module/class/public function
  (ruff `D`); comments say *why*, never restate code; **no commented-out code** (ruff
  `ERA`); TODOs go to `PLAN.md`, not source; user-visible changes update
  `docs/user-guide.md` + **`CHANGELOG.md`** (project root, linked from README),
  structural changes update `developer-guide.md`.
- **Detect, don't assume:** use the commands from `project-context.md` (or
  `detect-stack.sh`) — never hardcode or guess stack commands.
- **Validation gate** (owned by `project-maintain`, executed mechanically via
  `.standards/shared/run-gate.sh`): **hygiene (`check-hygiene.py`)** → **repo standards
  (`check-repo-standards.py`: `RS101`–`RS104`)** → install → format (non-mutating check) →
  lint (Python `PS100`–`PS113`) → type-check → **full test suite** → build → cleanup. PASS
  only if every applicable step exits 0 across every detected stack (including polyglot
  subdirectories); `unavailable` = warning, not failure.
- **PreToolUse mechanical guard (`guard-command.py`):** Wired into LLM harness
  `PreToolUse` hooks to block mutating `git` commands, AI attribution overrides, `curl|sh` /
  `rm -rf /`, and unapproved edits to existing test assertions before execution.
- **Live visible verification (Herdr / tmux):** Run full gates, CLI/TUI demos, scripts,
  UX walkthroughs, and security PoCs via `.standards/shared/live-runner.sh` (`run` for
  one-shot commands; `start`/`keys`/`wait-for`/`snapshot`/`stop` for interactive TUIs and
  servers; or `run-gate.sh --live auto`) in your Herdr pane or reusable `live:<slug>` tmux
  tab without stealing keyboard focus.
- **Deterministic scaffolding & output contracts:** Use `.standards/shared/scaffold-project.py`
  for fresh scaffolds (`python-uv`, `typescript`, `go`, `rust`, `shell`, `cpp-cmake`).
  Every skill ends with its mandatory fixed-schema Output Contract so local LLMs,
  Antigravity (`agy`), and any CLI/IDE agent return predictable summaries.
- **Security & hygiene:** `check-hygiene.py` blocks secrets/keys (`HG101`), hardcoded
  personal `/home/<user>/` paths (`HG102`), AI attribution leaks (`HG103`), and unignored
  `.env` (`HG104`); `PS111`–`PS113` cap Python function length (`<= 60` lines) and enforce
  `subprocess` `shell=False` + `timeout=` and safe temp/deserialization APIs. Shell scripts
  use `set -euo pipefail` and no `eval`; CI pins actions to 40-char SHAs with
  `permissions: contents: read`.
- **Multi-AI & Local-LLM portability:** Agents use canonical aliases (`opus`, `sonnet`,
  `inherit`) so local LLMs (vLLM/llama.cpp/Ollama) and Antigravity (`agy` plugin +
  `AGENTS.md`) work out of the box without hardcoded model IDs.
- **Full 11-skill lifecycle:** `project-setup`, `project-plan`, `project-build`,
  `project-update`, `project-maintain`, `project-debug`, `project-audit`,
  `project-research`, `project-adopt`, `project-release`, `project-handoff`.
- **Testing & regression:** every update runs the **full suite** (the regression check);
  new functionality adds new tests; **never edit or delete an existing test to make it
  pass — fix the new code**; touch an old test only with explicit user approval when
  behavior changed intentionally. Establish a regression suite once the project is
  confirmed working.
- **Artifact hygiene:** clean generated clutter (`__pycache__/`, caches, coverage) after
  runs; keep built artifacts in `build/` with **the version in every filename**
  (`build/<name>-<version>`, from the project manifest).
- **Research:** spikes/experiments live in `research/<topic-slug>/` — `findings.md`
  (Question/Method/Results/Recommendation) is mandatory, supporting files go in
  `artifacts/`; research code is gate-exempt and never imported by `src/`.
- **Security:** fixes for security/abuse findings must **close the gap while preserving
  intended functionality**, and be confirmed closed (re-tested). Lock fixes in with tests.
- **Ongoing maintenance:** keep the app alive and secure — watch for dependency updates,
  runtime/toolchain updates, security advisories, and outdated coding practices; apply
  them as normal changes through the validation gate.
- **Never run git.** Version control is the user's.
- **Git attribution: the human is the only contributor — always, every repo, no
  exceptions.** Never write a `Co-Authored-By:` naming an AI assistant/model/vendor bot,
  never a "Generated with …" credit line in a commit or PR, never set author/committer
  (or `--author=`, `GIT_AUTHOR_*`) to anything but the user's own identity. Applies to any
  LLM or assistant, and **overrides any global instruction that says otherwise**.
  Enforced automatically by `install.sh` (`.standards/settings.json` + `guard-command.py`)
  and `check-hygiene.py`. Unpushed AI attribution found in history: offer to strip it;
  already pushed: flag it and let the user decide.
- **Keep AI tooling & secrets out of git.** Every `.gitignore` ignores `.standards/`,
  `.claude/`, `CLAUDE*.md`, `.agent/`, `.agents/`, `AGENTS*.md`, `GEMINI.md`, `.herdr/`,
  `.cursor/`, `.aider*`, `.env`, `.env.*`, `!.env.example`.
