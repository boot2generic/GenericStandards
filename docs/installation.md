# Installation

This guide explains how to install GenericStandards into a project repository or a user profile, how multi-agent auto-detection works, and how backups and settings are managed.

Parent: [README.md](../README.md)

## Install Modes

| Mode | Command | Default Behavior (`--targets auto`) |
|---|---|---|
| Project (default) | `./install.sh --project [DIR]` | Installs `DIR/.standards/`, `DIR/AGENTS.md`, `DIR/.agents/{skills,hooks}.json`, plus `claude` or `cursor` files if those folders already exist in `DIR`. |
| User | `./install.sh --user` | Installs `${XDG_DATA_HOME:-~/.local/share}/generic-standards/`, the native Antigravity (`agy`) plugin, and every other detected user-level agent harness on the machine. |

In `--project` mode, `DIR` defaults to the current working directory. In `--user` mode, the installer rewrites relative `.standards/shared/` and `.standards/agents/` references inside installed skills and agents to absolute paths before syncing them into each detected harness.

> **Warning:** Do not run `./install.sh --project .` inside the GenericStandards source repository. The installer detects self-installation and exits with an error.

## Supported Agent Harnesses and Auto-Detection

By default (`--targets auto`), the installer configures core targets (`standards`, `agents-md`, `agy`) and automatically enables any additional harness detected in `$HOME` or `DIR`. Clean machines never receive directories for agents that are not installed.

| Target Name | Auto-Detection Trigger | `--user` Paths Written | `--project DIR` Paths Written |
|---|---|---|---|
| `standards` | Always enabled in `auto` | `~/.local/share/generic-standards/{skills,agents,shared,settings.json}` | `DIR/.standards/{skills,agents,shared,settings.json}` |
| `agents-md` | Always enabled in `auto` | `~/.local/share/generic-standards/AGENTS.md` | `DIR/AGENTS.md` (managed block) |
| `agy` | Always enabled in `auto` | `~/.gemini/config/plugins/generic-standards/` (plugin + `rules/AGENTS.md` + `hooks.json` + 11 skills) | `DIR/.agents/skills.json`, `DIR/.agents/hooks.json` |
| `claude` | `~/.claude` or `~/.local/bin/claude` (`--user`); `DIR/.claude` or `DIR/CLAUDE.md` (`--project`) | `~/.claude/{skills,agents,shared,settings.json,CLAUDE.md}` | `DIR/.claude/{skills,agents,settings.json}`, `DIR/CLAUDE.md` |
| `codex` | `~/.codex` or `~/.local/bin/codex` (`--user`) | `~/.codex/AGENTS.md` (also enables `agents-dir`) | Reads `DIR/AGENTS.md` |
| `opencode` | `~/.config/opencode` or `~/.local/bin/opencode` (`--user`) | `~/.config/opencode/{AGENTS.md,skills/project-*}` | Reads `DIR/AGENTS.md` |
| `cursor` | `~/.cursor` or `~/.local/bin/cursor` (`--user`); `DIR/.cursor` (`--project`) | `~/.cursor/rules/generic-standards.mdc` | `DIR/.cursor/rules/generic-standards.mdc` |
| `agents-dir` | `~/.agents` or `codex` active (`--user`) | `~/.agents/skills/project-*` | Uses `DIR/.agents/skills.json` |

## Command Options

| Option | Behavior |
|---|---|
| `--project [DIR]` | Install into `DIR/.standards/` and detected project harnesses. |
| `--user` | Install globally into user storage and every detected user agent harness. |
| `--targets LIST` | Choose `auto` (default), `all`, or a comma-separated subset of target names from the table above. |
| `--no-telemetry` | Merge offline privacy environment variables and deny `WebFetch` and `WebSearch` in `settings.json`. |
| `--local-llm` | Alias of `--no-telemetry` for offline local-LLM setups. |
| `--telemetry-only` | Merge privacy environment variables while removing `WebFetch` and `WebSearch` from `permissions.deny`. |
| `--allow-web` | Remove `WebFetch` and `WebSearch` from `permissions.deny` in `settings.json`. |
| `--no-hooks` | Skip registering the `guard-command.py` `PreToolUse` hook in `settings.json` and `hooks.json`. |
| `--force` | Overwrite existing suite-owned files without interactive confirmation prompts. |
| `--dry-run` | Print planned operations without creating, modifying, or deleting any file. |
| `-h`, `--help` | Display usage help and exit. |

## Install Procedure

1. Preview which targets the installer detects before writing files:
   ```sh
   ./install.sh --user --dry-run
   ```
2. Install globally for all detected agents on your machine (for example, Antigravity and Claude Code):
   ```sh
   ./install.sh --user --force
   ```
3. To target specific harnesses explicitly, pass `--targets`:
   ```sh
   ./install.sh --user --targets standards,agy,claude --force
   ```
4. Restart your LLM harness or reload skills so each agent loads the updated rules and hooks.

## Backups and Preserved Files

- Before replacing an existing suite-owned file or `settings.json`, the installer backs up the original under `<target>/.skill-backups/<YYYYMMDD-HHMMSS>/`.
- Unrelated user skills, plugins, sessions, credentials, and text outside `<!-- BEGIN GENERIC-STANDARDS -->` markers in `AGENTS.md` or `CLAUDE.md` are never modified.
- `shared/project-context.md` is installed once as a template and is never overwritten during reinstalls.

## `settings.json` Merging and Privacy Mode

The installer updates `settings.json` atomically while preserving existing keys (`model`, `env`), unrelated hooks, and file permissions (defaulting to `0600` on new files).

| Setting | Written Value |
|---|---|
| `includeCoAuthoredBy` | `false` (no AI authorship trailers) |
| `attribution` | `{"commit": "", "pr": ""}` (no automatic AI credit lines) |
| `hooks.PreToolUse` | Deduplicated `guard-command.py` entry matching `Bash|Edit|MultiEdit|Write` (unless `--no-hooks`) |
| `env` (`--no-telemetry` / `--telemetry-only`) | Sets `DO_NOT_TRACK=1`, `DISABLE_TELEMETRY=1`, `DISABLE_ERROR_REPORTING=1`, `DISABLE_AUTOUPDATER=1`, `DISABLE_UPDATES=1`, `DISABLE_GROWTHBOOK=1`, `DISABLE_BUG_COMMAND=1`, `DISABLE_FEEDBACK_COMMAND=1`, and `DISABLE_INSTALLATION_CHECKS=1` |
| `permissions.deny` (`--no-telemetry`) | Adds `WebFetch` and `WebSearch` (unless `--allow-web` is set) |
| `permissions.deny` (`--telemetry-only` / `--allow-web`) | Removes `WebFetch` and `WebSearch` while keeping unrelated deny entries |
