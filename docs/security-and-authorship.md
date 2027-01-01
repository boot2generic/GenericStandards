# Security and Authorship

This guide explains how GenericStandards enforces human-only Git authorship, blocks unsafe commands via `guard-command.py`, scans repository hygiene, and isolates local AI tooling.

Parent: [README.md](../README.md)

## Human-Only Git Authorship

Human contributors own every commit and pull request. No LLM or AI assistant is ever credited as a Git author or contributor.

- Never add a `Co-Authored-By:` trailer naming an AI assistant, model, or vendor bot.
- Never include a "Generated with" or "Created by" AI credit line in commits, pull requests, or release notes.
- Never override commit author or committer fields (`--author=`, `GIT_AUTHOR_*`, `GIT_COMMITTER_*`) with non-human identities.
- If unpushed history contains AI attribution, report it and offer to remove it. If it is already pushed, report it and let the user decide.

### Automated Enforcement

1. `install.sh` writes `"includeCoAuthoredBy": false` and `"attribution": {"commit": "", "pr": ""}` into `<target>/settings.json`.
2. `install.sh` wires `shared/guard-command.py` as a `PreToolUse` hook to reject AI attribution overrides before execution.
3. `shared/check-hygiene.py` (`HG103`) fails the validation gate if tracked files contain unnegated AI attribution text.

## `PreToolUse` Command Guard (`guard-command.py`)

`shared/guard-command.py` auto-detects the harness JSON protocol on stdin (`toolCall` protojson for Antigravity, `tool_name` JSON for CLI harnesses) and returns `allow`, `ask`, or `deny`.

| Protected Action | Decision | Details |
|---|---|---|
| Mutating Git commands | `deny` | Blocks `init`, `clone`, `add`, `commit`, `push`, `pull`, `merge`, `rebase`, `reset`, `checkout`, `switch`, `restore`, `clean`, `stash`, `tag`, `rm`, `mv`, mutating `branch`/`remote`/`submodule`/`config`, and similar write commands. |
| AI attribution overrides | `deny` | Blocks `GIT_AUTHOR_*`, `GIT_COMMITTER_*`, `--author=`, and prohibited AI `Co-Authored-By:` strings. |
| Destructive shell commands | `deny` | Blocks `curl`/`wget` piped to a shell (`curl ... | sh`), shell fork bombs, and `rm -rf` targeting `/`, `~`, or `$HOME`. |
| Unbounded parallel builds | `deny` | Blocks bare `make -j` / `gmake -j` / `--jobs` without a positive integer worker cap (allows `make -j4`, `--jobs=4`). |
| Unbounded detached jobs | `deny` | Blocks `disown` and unwrapped `nohup`/`setsid` background jobs unless wrapped in `safe-run.sh`, `live-runner.sh`, or `systemd-run` with `MemoryMax=`. |
| Installed referee tampering | `deny` | Blocks edits to installed `.standards/shared/` gate and checker scripts (`project-context.md` remains writable). |
| Existing gate-config edits | `ask` (or `deny`) | Prompts before modifying existing linter/type-checker configs (`ruff.toml`, `mypy.ini`, `tsconfig.json`, `.golangci.yml`, `eslint.config.*`, `.eslintrc*`); creating new configs stays allowed. |
| Existing test modifications | `ask` (or `deny`) | Prompts before modifying or deleting existing test files; creating new test files or pure additions remain allowed. |

### Guard Controls and Overrides

> **Warning:** Inline command prefixes such as `GENERIC_STANDARDS_GUARD_OFF=1 <cmd>` are intentionally ignored. Only the hook's parent process environment is trusted.

| Control | Behavior |
|---|---|
| `GENERIC_STANDARDS_GUARD_OFF=1` | Emergency bypass when exported in the hook's parent environment. |
| `GENERIC_STANDARDS_STRICT_TEST_DENY=1` | Escalate existing test edits from `ask` to hard `deny`. |
| `.standards/.allow-test-edit` | Temporary repository marker file allowing approved edits to existing tests. |
| `.standards/.allow-config-edit` | Temporary repository marker file allowing approved edits to existing linter or type-checker configs. |

## Repository Hygiene Scanner (`check-hygiene.py`)

Run `python3 .standards/shared/check-hygiene.py .` to scan tracked text files (up to 2 MiB, skipping build caches and `.git`).

| Code | What It Blocks | Allowed Exceptions |
|---|---|---|
| `HG101` | Private key blocks, AWS keys, GitHub tokens, API keys, Slack tokens, and Google API keys. | Lines annotated with `# hygiene: ignore` or `<!-- hygiene: ignore -->`. |
| `HG102` | Hardcoded personal home paths (`/home/<user>/` or `/Users/<user>/`). | Placeholder users (`user`, `username`, `alice`, `bob`, `example`, `runner`, `ubuntu`, `debian`, `root`, `test`, `app`, `dev`, `ci`). |
| `HG103` | Prohibited AI `Co-Authored-By:` or "Generated with" credit lines in tracked files. | Rule or documentation lines containing an explicit negation word (`never`, `no`, `not`, `without`, `forbidden`) on the same line. |
| `HG104` | Presence of a `.env` file without a matching `.gitignore` rule. | `.env.example` templates and properly ignored `.env` files. |

## `.gitignore` Isolation

Every `.gitignore` created by `scaffold-project.py` (and this repository's `.gitignore`) excludes local AI tooling directories and secret files so they never enter version control:

```gitignore
.standards/
.claude/
CLAUDE.md
CLAUDE.local.md
.agent/
.agents/
AGENTS.md
AGENTS.local.md
GEMINI.md
.herdr/
.cursor/
.aider*
.env
.env.*
!.env.example
```
