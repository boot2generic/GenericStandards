# GenericStandards

GenericStandards provides a portable, vendor-neutral suite of general LLM skills, subagent specifications, deterministic quality gates, and engineering rules. Every tool works identically across local LLMs, `AGENTS.md` harnesses, Herdr, Antigravity (`agy`), and CLI or IDE agents.

The suite standardizes the software lifecycle: scaffold, plan, build, update, and maintain. Shared shell and Python scripts run stack detection, hygiene scanning, validation, and visible terminal execution.

## Supported Stacks and Harnesses

| Category | Supported Targets |
|---|---|
| Languages & Stacks | Python (`uv`/pytest/ruff/mypy), JavaScript/TypeScript, Go, Rust, Shell, C++ (CMake), polyglot repositories, and Makefile fallback |
| LLM Harnesses | Local LLMs (`vLLM`, `llama.cpp`, `Ollama`), `AGENTS.md` harnesses, Herdr, Antigravity (`agy`), and CLI or IDE coding agents |
| Canonical Model Aliases | `opus`, `sonnet`, and `inherit` (no hardcoded vendor model release IDs) |

## Quick Install

Run `install.sh` from this repository to install the suite into a project or user profile.

```sh
# Install into a project (.standards/, AGENTS.md, .agents/, plus detected .claude/.cursor)
./install.sh --project /path/to/project

# Install globally for every detected agent (Antigravity, Claude Code, Codex, OpenCode, Cursor, ~/.agents)
./install.sh --user --force

# Install globally with telemetry disabled while keeping WebFetch/WebSearch enabled
./install.sh --user --telemetry-only --force

# Install globally with offline privacy controls (DO_NOT_TRACK and WebFetch/WebSearch deny)
./install.sh --user --no-telemetry --force

# Preview detected targets and actions without modifying files
./install.sh --user --dry-run
```

> **Note:** The installer refuses to install into its own source repository. It backs up replaced suite files to `.skill-backups/<timestamp>/` and preserves `shared/project-context.md`.

## Documentation Index

| Document | Scope |
|---|---|
| [docs/installation.md](docs/installation.md) | Project and user installs, target flags, backups, privacy mode, and `settings.json` merging |
| [docs/completeness-mandate.md](docs/completeness-mandate.md) | "Boil the lake, flag the ocean", No-Cheat intent integrity, and `RS105`/`RS106`/`PS114` enforcement |
| [docs/skills.md](docs/skills.md) | All 11 lifecycle skills, execution order, and mandatory Output Contracts |
| [docs/agents-and-gate.md](docs/agents-and-gate.md) | 5 subagent roles, `detect-stack.sh`, 9-stage `run-gate.sh`, and `HG`/`PS`/`RS` rule codes |
| [docs/live-verification.md](docs/live-verification.md) | Visible PTY execution with `live-runner.sh` across Herdr, tmux, and headless fallback |
| [docs/security-and-authorship.md](docs/security-and-authorship.md) | Human-only Git authorship, `guard-command.py`, `check-hygiene.py`, and `.gitignore` isolation |
| [shared/standards-digest.md](shared/standards-digest.md) | Condensed must-follow engineering standards for all skills and agents |
| [shared/project-standards.md](shared/project-standards.md) | Complete engineering standards reference |

## Core Rules Summary

- **Boil the lake, flag the ocean:** Align upfront in `project-plan`, deliver 100% of the bounded task permanently (`RS105`, `PS114`), and flag unrelated platform rewrites as separate scope.
- **No-cheat & intent integrity:** Honor original product intent without gaming tests, weakening gate configs, or adding blanket suppressions (`RS106`); security research remains free to break target assumptions locally.
- **Single validation path:** Run `shared/run-gate.sh` to execute hygiene, repository standards, and every stack check identically across all agents (each step bounded via `shared/safe-run.sh`).
- **Resource & harness safety:** Run heavy scripts via `shared/safe-run.sh` (cgroup v2 `MemoryMax`, `MemorySwapMax=0`, automatic orphan reaping), check `safe-run.sh check` before spawning subagents, and bound Python caches (`PS115`).
- **Deterministic stack detection:** Run `shared/detect-stack.sh` instead of guessing project build or test commands.
- **Protected regression suite:** Add tests for new features. Never edit or delete existing tests without explicit user approval.
- **Strict Git boundary:** Never run mutating Git commands from an agent. Version control belongs solely to the user.
- **Human-only authorship:** Never credit an AI assistant or LLM as a Git author or contributor. Never add AI `Co-Authored-By:` trailers or credit lines.
- **Modular documentation:** Write documentation in Simplified Technical English (STE) and keep each page under 200 lines.

## Test and Lint the Suite

Run the built-in test and lint targets after modifying suite scripts or rules.

```sh
make test    # Run detect-stack, install, python-standards, hygiene, live-runner, run-gate, guard, and scaffold suites
make lint    # Run bash -n, check-hygiene.py, check-repo-standards.py, and shellcheck (when installed)
```

## License

This repository is licensed under **AGPL-3.0-or-later** (see [LICENSE](LICENSE)) with mandatory attribution and trademark terms in [NOTICE](NOTICE).

For closed-source, proprietary, or commercial licensing without AGPL-3.0 obligations, contact `boot2generic` at [https://github.com/boot2generic](https://github.com/boot2generic).
