# Installation

This guide explains how to install GenericStandards into a project repository or a user profile, configure targets, and manage backups and settings.

Parent: [README.md](../README.md)

## Install Modes

| Mode | Command | Target Locations |
|---|---|---|
| Project (default) | `./install.sh --project [DIR]` | `DIR/.standards/`, `DIR/AGENTS.md`, `DIR/.agents/skills.json`, `DIR/.agents/hooks.json` |
| User | `./install.sh --user` | `${XDG_DATA_HOME:-~/.local/share}/generic-standards/` and `~/.gemini/config/plugins/generic-standards/` |

In `--project` mode, `DIR` defaults to the current working directory. In `--user` mode, the installer rewrites relative `.standards/shared/` and `.standards/agents/` references inside installed skills and agents to absolute paths under the user data directory.

> **Warning:** Do not run `./install.sh --project .` inside the GenericStandards source repository. The installer detects self-installation and exits with an error.

## Command Options

| Option | Behavior |
|---|---|
| `--project [DIR]` | Install into `DIR/.standards/` and update project harness files. |
| `--user` | Install into user data storage and stage the native Antigravity (`agy`) plugin. |
| `--targets LIST` | Select a comma-separated subset of targets: `standards`, `agents-md`, `agy` (default: all three). |
| `--no-telemetry` | Merge offline privacy environment variables and deny `WebFetch` and `WebSearch` in `settings.json`. |
| `--local-llm` | Alias of `--no-telemetry` for offline local-LLM setups. |
| `--no-hooks` | Skip registering the `guard-command.py` `PreToolUse` hook in `settings.json` and `hooks.json`. |
| `--force` | Overwrite existing suite-owned files without interactive confirmation prompts. |
| `--dry-run` | Print planned operations without creating, modifying, or deleting any file. |
| `-h`, `--help` | Display usage help and exit. |

## Install Procedure

1. Preview the install targets before writing files:
   ```sh
   ./install.sh --project /path/to/project --dry-run
   ```
2. Run the project install (or `--user` for a global install):
   ```sh
   ./install.sh --project /path/to/project
   ```
3. To install only specific integrations, pass `--targets`:
   ```sh
   ./install.sh --project /path/to/project --targets standards,agents-md,agy
   ```
4. Restart your LLM harness or reload skills so the harness detects the installed components.

## Target Details

### Project Target (`.standards/`, `AGENTS.md`, `.agents/`)

- Copies all 11 skills, 5 subagent specs, and 12 shared files into `.standards/` and marks the 8 shared scripts executable.
- Writes or updates a managed `<!-- BEGIN GENERIC-STANDARDS -->` block in `AGENTS.md` without altering existing user notes.
- Registers `.standards/skills` in `.agents/skills.json` and registers `guard-command.py` in `.agents/hooks.json` (unless `--no-hooks` is set).

### User Target and Antigravity (`agy`) Plugin

- Installs suite files under `~/.local/share/generic-standards/` (or `$XDG_DATA_HOME/generic-standards/`).
- Stages a native Antigravity plugin at `${AGY_CONFIG_DIR:-~/.gemini/config}/plugins/generic-standards/` containing `plugin.json`, `hooks.json`, `rules/AGENTS.md`, and all 11 skills.
- Strips harness-specific `allowed-tools:` frontmatter from plugin skill copies so `agy plugin validate --strict` passes with zero warnings.

## Backups and Preserved Files

- Before replacing an existing suite-owned file or `settings.json`, the installer copies the original to `<target>/.skill-backups/<YYYYMMDD-HHMMSS>/`.
- Existing Antigravity plugins are backed up to `${AGY_CONFIG_DIR:-~/.gemini/config}/.skill-backups/<timestamp>/`.
- The installer never modifies skills, agents, or files outside its own component list.
- `shared/project-context.md` is installed once as a template and is never overwritten during reinstalls.

## `settings.json` Merging and Privacy Mode

The installer updates `<target>/settings.json` atomically while preserving existing keys, unrelated hooks, and file permissions (defaulting to `0600` on new files).

| Setting | Written Value |
|---|---|
| `includeCoAuthoredBy` | `false` (no AI authorship trailers) |
| `attribution` | `{"commit": "", "pr": ""}` (no automatic AI credit lines) |
| `hooks.PreToolUse` | Deduplicated `guard-command.py` entry matching `Bash|Edit|MultiEdit|Write` (unless `--no-hooks`) |
| `env` (`--no-telemetry`) | Sets `DO_NOT_TRACK=1`, `DISABLE_TELEMETRY=1`, `DISABLE_ERROR_REPORTING=1`, `DISABLE_AUTOUPDATER=1`, `DISABLE_UPDATES=1`, `DISABLE_GROWTHBOOK=1`, `DISABLE_BUG_COMMAND=1`, `DISABLE_FEEDBACK_COMMAND=1`, and `DISABLE_INSTALLATION_CHECKS=1` |
| `permissions.deny` (`--no-telemetry`) | Adds `WebFetch` and `WebSearch` |
