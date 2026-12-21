#!/usr/bin/env bash
#
# install.sh — install the GenericStandards General LLM project-lifecycle skill
# suite for any LLM workflow: local LLMs (vLLM / llama.cpp / Ollama),
# AGENTS.md-compatible harnesses, Herdr, Antigravity (agy), and CLI/IDE agents.
#
# Installs:
#   skills/  : 11 general LLM skills (project-setup, project-plan, project-build,
#              project-update, project-maintain, project-debug, project-audit,
#              project-research, project-adopt, project-release, project-handoff)
#   agents/  : tasking-agent, coder-agent, testing-agent, user-agent, adversary-agent
#   shared/  : detect-stack.sh, check-python-standards.py, check-hygiene.py,
#              check-repo-standards.py, guard-command.py, scaffold-project.py,
#              live-runner.sh, run-gate.sh, stack-detection.md,
#              project-standards.md, standards-digest.md,
#              project-context.md (template; never overwritten)
#   settings : sets "includeCoAuthoredBy": false, "attribution": {"commit":"","pr":""},
#              and PreToolUse guard hook in <target>/settings.json (preserving keys & mode).
#   agy      : project mode writes .agents/{skills,hooks}.json; user mode installs a
#              native Antigravity plugin at ~/.gemini/config/plugins/generic-standards/.
#   AGENTS.md: project mode writes/updates a managed block in <project>/AGENTS.md so
#              any AGENTS.md-compatible LLM harness shares the digest and tool paths.
#
# Modes:
#   --project [DIR]   Install into DIR/.standards/ (default; DIR defaults to current dir).
#   --user            Install into ${XDG_DATA_HOME:-~/.local/share}/generic-standards/
#                     and ~/.gemini/config/plugins/generic-standards/.
#                     Rewrites .standards/shared/ and .standards/agents/ refs to absolute paths.
#
# Options:
#   --targets LIST    Comma-separated targets: standards,agents-md,agy (default: all three).
#   --no-telemetry    Also merge generic offline/privacy env kill-switches and
#   --local-llm       WebFetch/WebSearch deny into settings.json (alias of --no-telemetry).
#   --no-hooks        Skip installing PreToolUse safety hooks (guard-command.py).
#   --force           Overwrite suite-owned components without prompting (backed up first).
#   --dry-run         Show what would happen without changing anything.
#   -h, --help        Show this help.

set -euo pipefail

# ----- what we own (never touch anything else) -----
SKILLS=(
  project-setup
  project-plan
  project-update
  project-maintain
  project-build
  project-debug
  project-audit
  project-research
  project-adopt
  project-release
  project-handoff
)
AGENTS=(tasking-agent coder-agent testing-agent user-agent adversary-agent)
SHARED_FILES=(
  detect-stack.sh
  check-python-standards.py
  check-hygiene.py
  check-repo-standards.py
  guard-command.py
  scaffold-project.py
  live-runner.sh
  run-gate.sh
  stack-detection.md
  project-standards.md
  standards-digest.md
)
EXEC_SHARED=(
  detect-stack.sh
  check-python-standards.py
  check-hygiene.py
  check-repo-standards.py
  guard-command.py
  scaffold-project.py
  live-runner.sh
  run-gate.sh
)
CONTEXT_FILE="project-context.md"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$SCRIPT_DIR"

# ----- defaults / arg parsing -----
MODE="project"
PROJECT_DIR="$(pwd)"
TARGETS_CSV="standards,agents-md,agy"
NO_TELEMETRY=0
ENABLE_HOOKS=1
FORCE=0
DRY_RUN=0

usage() { sed -n '2,37p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit "${1:-0}"; }

while [ $# -gt 0 ]; do
  case "$1" in
    --user)         MODE="user"; shift ;;
    --project)      MODE="project"; shift; if [ $# -gt 0 ] && [[ "$1" != --* ]]; then PROJECT_DIR="$1"; shift; fi ;;
    --targets)      TARGETS_CSV="$2"; shift 2 ;;
    --no-telemetry|--local-llm) NO_TELEMETRY=1; shift ;;
    --no-hooks)     ENABLE_HOOKS=0; shift ;;
    --force)        FORCE=1; shift ;;
    --dry-run)      DRY_RUN=1; shift ;;
    -h|--help)      usage 0 ;;
    *) echo "Unknown option: $1" >&2; usage 1 ;;
  esac
done

has_target() {
  case ",${TARGETS_CSV}," in
    *",$1,"*) return 0 ;;
    *) return 1 ;;
  esac
}

if [ "$MODE" = "user" ]; then
  DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
  TARGET="${DATA_HOME%/}/generic-standards"
  PROJ_ROOT=""
else
  PROJ_ROOT="${PROJECT_DIR%/}"
  TARGET="${PROJ_ROOT}/.standards"
fi
AGY_CFG_DIR="${AGY_CONFIG_DIR:-$HOME/.gemini/config}"

# ----- sanity checks -----
SRC_REAL="$(cd "$SRC" && pwd -P)"
if [ "$MODE" = "project" ] && [ -d "$PROJ_ROOT" ] && [ "$SRC_REAL" = "$(cd "$PROJ_ROOT" && pwd -P)" ]; then
  echo "ERROR: target project ($PROJ_ROOT) is the suite's own source repository —" >&2
  echo "       run with --project OTHER_DIR or --user instead." >&2
  exit 1
fi
if [ -d "$TARGET" ] && [ "$SRC_REAL" = "$(cd "$TARGET" && pwd -P)" ]; then
  echo "ERROR: target ($TARGET) is the suite's own source directory — refusing self-install." >&2
  exit 1
fi
for d in skills agents shared; do
  [ -d "$SRC/$d" ] || { echo "ERROR: missing $SRC/$d" >&2; exit 1; }
done

TS="$(date +%Y%m%d-%H%M%S)"
BACKUP="$TARGET/.skill-backups/$TS"

say() { printf '%s\n' "$*"; }
run() {
  if [ "$DRY_RUN" = 1 ]; then
    say "  [dry-run] $*"
  else
    "$@"
  fi
}

say "Installing GenericStandards General LLM skill suite"
say "  source:  $SRC"
say "  target:  $TARGET   (mode: $MODE, targets: $TARGETS_CSV)"
[ "$DRY_RUN" = 1 ] && say "  *** DRY RUN — no changes will be made ***"
say ""

backup_existing() {
  local rel="$1"
  local full="$TARGET/$rel"
  [ -e "$full" ] || return 0
  run mkdir -p "$BACKUP/$(dirname "$rel")"
  run cp -R "$full" "$BACKUP/$rel"
  say "  backed up existing $rel"
}

install_item() {
  local src="$1" rel="$2"
  local full="$TARGET/$rel"
  if [ -e "$full" ] && [ "$FORCE" != 1 ] && [ "$DRY_RUN" != 1 ]; then
    printf "  '%s' exists. Replace? [y/N] " "$rel"
    read -r ans </dev/tty || ans="n"
    case "$ans" in y|Y) ;; *) say "  skipped $rel"; return 0 ;; esac
  fi
  backup_existing "$rel"
  run rm -rf -- "$full"
  run cp -R -- "$src" "$full"
  say "  installed $rel"
}

# ----- Canonical general LLM standards target (also hosts shared/ scripts for agy/AGENTS.md) -----
if has_target standards || has_target agy || has_target agents-md; then
  run mkdir -p "$TARGET/skills" "$TARGET/agents" "$TARGET/shared"

  say "Skills:"
  for s in "${SKILLS[@]}"; do
    [ -d "$SRC/skills/$s" ] || { say "  WARN: source skill missing: $s"; continue; }
    install_item "$SRC/skills/$s" "skills/$s"
  done

  say "Agents:"
  for a in "${AGENTS[@]}"; do
    [ -f "$SRC/agents/$a.md" ] || { say "  WARN: source agent missing: $a"; continue; }
    install_item "$SRC/agents/$a.md" "agents/$a.md"
  done

  say "Shared:"
  for f in "${SHARED_FILES[@]}"; do
    [ -f "$SRC/shared/$f" ] || { say "  WARN: source shared file missing: $f"; continue; }
    install_item "$SRC/shared/$f" "shared/$f"
  done
  if [ -e "$TARGET/shared/$CONTEXT_FILE" ]; then
    say "  kept existing shared/$CONTEXT_FILE (not overwritten)"
  else
    run cp -- "$SRC/shared/$CONTEXT_FILE" "$TARGET/shared/$CONTEXT_FILE"
    say "  installed shared/$CONTEXT_FILE (template)"
  fi

  for ex in "${EXEC_SHARED[@]}"; do
    [ "$DRY_RUN" = 1 ] || [ -f "$TARGET/shared/$ex" ] && run chmod +x "$TARGET/shared/$ex"
  done
fi

# ----- settings.json: attribution, PreToolUse guard hook, optional --no-telemetry -----
if has_target standards; then
  SETTINGS="$TARGET/settings.json"
  if [ "$MODE" = "user" ]; then
    GUARD_CMD="python3 \"$TARGET/shared/guard-command.py\""
  else
    GUARD_CMD="python3 .standards/shared/guard-command.py"
  fi
  say ""
  say "Settings (human-only attribution$([ "$ENABLE_HOOKS" = 1 ] && printf ' + PreToolUse guard')$([ "$NO_TELEMETRY" = 1 ] && printf ' + offline/local-LLM privacy')):"

  if [ "$DRY_RUN" = 1 ]; then
    say "  [dry-run] merge includeCoAuthoredBy=false and attribution={commit:\"\",pr:\"\"} into $SETTINGS"
    [ "$ENABLE_HOOKS" = 1 ] && say "  [dry-run] merge PreToolUse guard hook into $SETTINGS"
    [ "$NO_TELEMETRY" = 1 ] && say "  [dry-run] merge offline/local-LLM privacy env + WebFetch/WebSearch deny into $SETTINGS"
  elif command -v python3 >/dev/null 2>&1; then
    [ -f "$SETTINGS" ] && backup_existing "settings.json"
    python3 - "$SETTINGS" "$NO_TELEMETRY" "$ENABLE_HOOKS" "$GUARD_CMD" <<'PY'
import json
import os
import stat
import sys
import tempfile
from pathlib import Path

path = Path(sys.argv[1])
no_telemetry = sys.argv[2] == "1"
enable_hooks = sys.argv[3] == "1"
guard_cmd = sys.argv[4]

existing_mode = 0o600
data = {}
if path.is_file():
    existing_mode = stat.S_IMODE(os.stat(path).st_mode)
    data = json.loads(path.read_text(encoding="utf-8"))

data["includeCoAuthoredBy"] = False
attr = data.get("attribution")
if not isinstance(attr, dict):
    attr = {}
attr["commit"] = ""
attr["pr"] = ""
data["attribution"] = attr

if enable_hooks:
    hooks = data.setdefault("hooks", {})
    if not isinstance(hooks, dict):
        hooks = {}
        data["hooks"] = hooks
    pre = hooks.get("PreToolUse")
    if not isinstance(pre, list):
        pre = []
    # Deduplicate any prior guard-command.py hook while preserving unrelated user hooks
    pre = [
        grp for grp in pre
        if not (
            isinstance(grp, dict)
            and any(
                isinstance(h, dict) and "guard-command.py" in str(h.get("command", ""))
                for h in (grp.get("hooks") or [])
            )
        )
    ]
    pre.append({
        "matcher": "Bash|Edit|MultiEdit|Write",
        "hooks": [
            {
                "type": "command",
                "command": guard_cmd,
            }
        ],
    })
    hooks["PreToolUse"] = pre

if no_telemetry:
    env = data.setdefault("env", {})
    env.update({
        "DISABLE_TELEMETRY": "1",
        "DISABLE_ERROR_REPORTING": "1",
        "DISABLE_AUTOUPDATER": "1",
        "DISABLE_UPDATES": "1",
        "DISABLE_GROWTHBOOK": "1",
        "DISABLE_BUG_COMMAND": "1",
        "DISABLE_FEEDBACK_COMMAND": "1",
        "DISABLE_INSTALLATION_CHECKS": "1",
        "DO_NOT_TRACK": "1",
    })
    perms = data.setdefault("permissions", {})
    deny = set(perms.get("deny", []))
    deny.update(["WebFetch", "WebSearch"])
    perms["deny"] = sorted(deny)

path.parent.mkdir(parents=True, exist_ok=True)
fd, tmp_name = tempfile.mkstemp(prefix=".settings.", dir=str(path.parent))
try:
    with os.fdopen(fd, "w", encoding="utf-8") as fh:
        json.dump(data, fh, indent=2)
        fh.write("\n")
    os.chmod(tmp_name, existing_mode)
    os.replace(tmp_name, path)
except Exception:
    try:
        os.unlink(tmp_name)
    except OSError:
        pass
    raise
PY
    say "  updated $SETTINGS (includeCoAuthoredBy=false, attribution cleared, mode preserved)"
  else
    if [ ! -f "$SETTINGS" ]; then
      printf '{\n  "includeCoAuthoredBy": false,\n  "attribution": {\n    "commit": "",\n    "pr": ""\n  }\n}\n' >"$SETTINGS"
      chmod 0600 "$SETTINGS"
      say "  created $SETTINGS"
    elif command -v jq >/dev/null 2>&1; then
      backup_existing "settings.json"
      tmp="$(mktemp)"
      if jq '.includeCoAuthoredBy = false | .attribution = ((.attribution // {}) + {"commit": "", "pr": ""})' "$SETTINGS" >"$tmp" 2>/dev/null && [ -s "$tmp" ]; then
        mv "$tmp" "$SETTINGS"
        say "  merged attribution rules into $SETTINGS (via jq)"
      else
        rm -f "$tmp"
        say "  WARN: could not merge $SETTINGS via jq"
      fi
    else
      say "  WARN: could not merge $SETTINGS automatically (no python3/jq)."
    fi
  fi
fi

# ----- user-mode: rewrite relative .standards/ refs to absolute paths -----
if [ "$MODE" = "user" ]; then
  say ""
  say "Rewriting shared/agent references to absolute paths (user install)…"
  ABS_SHARED="$TARGET/shared/"
  ABS_AGENTS="$TARGET/agents/"
  rewrite() {
    local file="$1"
    [ -f "$file" ] || return 0
    if [ "$DRY_RUN" = 1 ]; then say "  [dry-run] rewrite $file"; return 0; fi
    local tmp
    tmp="$(mktemp)"
    sed \
      -e "s#\.standards/shared/#${ABS_SHARED//#/\\#}#g" \
      -e "s#\.standards/agents/#${ABS_AGENTS//#/\\#}#g" \
      "$file" > "$tmp" && mv "$tmp" "$file"
  }
  for s in "${SKILLS[@]}"; do
    while IFS= read -r f; do rewrite "$f"; done < <(find "$TARGET/skills/$s" -name '*.md' 2>/dev/null)
  done
  for a in "${AGENTS[@]}"; do rewrite "$TARGET/agents/$a.md"; done
  say "  done."
fi

# ----- Antigravity (agy) / .agents target -----
if has_target agy; then
  say ""
  say "Antigravity (agy) / .agents:"
  if [ "$MODE" = "project" ]; then
    AGY_SKILLS_JSON="${PROJ_ROOT}/.agents/skills.json"
    AGY_HOOKS_JSON="${PROJ_ROOT}/.agents/hooks.json"
    if [ "$DRY_RUN" = 1 ]; then
      say "  [dry-run] register .standards/skills in $AGY_SKILLS_JSON"
      [ "$ENABLE_HOOKS" = 1 ] && say "  [dry-run] register PreToolUse guard in $AGY_HOOKS_JSON"
    elif command -v python3 >/dev/null 2>&1; then
      mkdir -p "${PROJ_ROOT}/.agents"
      python3 - "$AGY_SKILLS_JSON" <<'PY'
import json
import sys
from pathlib import Path

p = Path(sys.argv[1])
data = {}
if p.is_file():
    try:
        data = json.loads(p.read_text(encoding="utf-8"))
    except Exception:
        data = {}
entries = data.get("entries")
if not isinstance(entries, list):
    entries = []
if not any(isinstance(e, dict) and e.get("path") == ".standards/skills" for e in entries):
    entries.append({"path": ".standards/skills"})
data["entries"] = entries
p.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
PY
      say "  registered .standards/skills in $AGY_SKILLS_JSON"
      if [ "$ENABLE_HOOKS" = 1 ]; then
        python3 - "$AGY_HOOKS_JSON" <<'PY'
import json
import sys
from pathlib import Path

p = Path(sys.argv[1])
data = {}
if p.is_file():
    try:
        data = json.loads(p.read_text(encoding="utf-8"))
    except Exception:
        data = {}
data["generic-standards-guard"] = {
    "PreToolUse": [
        {
            "matcher": "run_command|edit_file|write_file",
            "hooks": [
                {
                    "type": "command",
                    "command": "python3 ../.standards/shared/guard-command.py",
                    "timeout": 10,
                }
            ],
        }
    ]
}
p.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
PY
        say "  registered PreToolUse guard hook in $AGY_HOOKS_JSON"
      fi
    else
      mkdir -p "${PROJ_ROOT}/.agents"
      printf '{\n  "entries": [\n    { "path": ".standards/skills" }\n  ]\n}\n' >"$AGY_SKILLS_JSON"
      say "  wrote $AGY_SKILLS_JSON"
    fi
  else
    AGY_PLUGIN="${AGY_CFG_DIR}/plugins/generic-standards"
    AGY_BACKUP="${AGY_CFG_DIR}/.skill-backups/$TS"
    if [ "$DRY_RUN" = 1 ]; then
      say "  [dry-run] install Antigravity plugin at $AGY_PLUGIN"
    else
      if [ -e "$AGY_PLUGIN" ]; then
        mkdir -p "$AGY_BACKUP"
        cp -R "$AGY_PLUGIN" "$AGY_BACKUP/generic-standards"
        say "  backed up existing Antigravity plugin"
      fi
      rm -rf -- "$AGY_PLUGIN"
      mkdir -p "$AGY_PLUGIN/rules" "$AGY_PLUGIN/skills"
      printf '{\n  "name": "generic-standards",\n  "version": "1.2.0",\n  "description": "Portable general LLM skills, deterministic quality gate, live runner, guard hooks, and standards."\n}\n' >"$AGY_PLUGIN/plugin.json"

      if [ "$ENABLE_HOOKS" = 1 ]; then
        python3 - "$AGY_PLUGIN/hooks.json" "$TARGET/shared/guard-command.py" <<'PY'
import json
import sys
from pathlib import Path

out = {
    "generic-standards-guard": {
        "PreToolUse": [
            {
                "matcher": "run_command|edit_file|write_file",
                "hooks": [
                    {
                        "type": "command",
                        "command": f'python3 "{sys.argv[2]}"',
                        "timeout": 10,
                    }
                ],
            }
        ]
    }
}
Path(sys.argv[1]).write_text(json.dumps(out, indent=2) + "\n", encoding="utf-8")
PY
      fi

      # Consolidated always-on rule file for Antigravity (well under 24 KB budget)
      {
        cat "$TARGET/shared/standards-digest.md"
        cat <<EOF

## Suite Tool Paths (User Install)
- Validation gate: \`$TARGET/shared/run-gate.sh [--live tab|pane|auto] [DIR]\`
- Live visible runner (Herdr / tmux): \`$TARGET/shared/live-runner.sh run|start|keys|wait-for|snapshot|stop\`
- Deterministic scaffolder: \`python3 $TARGET/shared/scaffold-project.py --stack <stack> --name <name>\`
- Stack detector: \`$TARGET/shared/detect-stack.sh [DIR]\`
- Python AST checker: \`$TARGET/shared/check-python-standards.py [DIR]\`
- Repo standards checker: \`$TARGET/shared/check-repo-standards.py [DIR]\`
- Hygiene / secret / attribution checker: \`$TARGET/shared/check-hygiene.py [DIR]\`
- PreToolUse guard hook: \`$TARGET/shared/guard-command.py\`
- Full standards: \`$TARGET/shared/project-standards.md\`
- Subagent role specs: \`$TARGET/agents/*.md\`
EOF
      } >"$AGY_PLUGIN/rules/AGENTS.md"

      # Stage skills with harness-specific frontmatter (`allowed-tools:`) stripped so
      # `agy plugin validate --strict` passes with zero warnings.
      for s in "${SKILLS[@]}"; do
        [ -d "$TARGET/skills/$s" ] || continue
        cp -R -- "$TARGET/skills/$s" "$AGY_PLUGIN/skills/$s"
        if [ -f "$AGY_PLUGIN/skills/$s/SKILL.md" ]; then
          tmp="$(mktemp)"
          awk '
            NR == 1 && /^---$/ { in_fm = 1; print; next }
            in_fm && /^---$/   { in_fm = 0; print; next }
            in_fm && /^allowed-tools:/ { next }
            { print }
          ' "$AGY_PLUGIN/skills/$s/SKILL.md" >"$tmp" && mv "$tmp" "$AGY_PLUGIN/skills/$s/SKILL.md"
        fi
      done
      say "  installed Antigravity plugin at $AGY_PLUGIN"
    fi
  fi
fi

# ----- AGENTS.md managed block (general LLM / Codex / OpenCode / Antigravity / Local-LLM rules) -----
if has_target agents-md; then
  if [ "$MODE" = "project" ]; then
    AGENTS_MD="${PROJ_ROOT}/AGENTS.md"
    CMD_PREFIX=".standards/shared"
  else
    AGENTS_MD="${TARGET}/AGENTS.md"
    CMD_PREFIX="${TARGET}/shared"
  fi
  say ""
  say "AGENTS.md (General LLM / Local-LLM / AGENTS.md-compatible harnesses):"
  if [ "$DRY_RUN" = 1 ]; then
    say "  [dry-run] update managed block in $AGENTS_MD"
  elif command -v python3 >/dev/null 2>&1; then
    python3 - "$AGENTS_MD" "$TARGET/shared/standards-digest.md" "$CMD_PREFIX" <<'PY'
import sys
from pathlib import Path

agents_md = Path(sys.argv[1])
digest_path = Path(sys.argv[2])
cmd_prefix = sys.argv[3]
begin = "<!-- BEGIN GENERIC-STANDARDS -->"
end = "<!-- END GENERIC-STANDARDS -->"

digest = digest_path.read_text(encoding="utf-8").strip()
block = (
    f"{begin}\n"
    f"{digest}\n\n"
    "### Suite Commands\n"
    f"- Full validation gate: `{cmd_prefix}/run-gate.sh [--live tab|pane|auto]`\n"
    f"- Live visible test/view runner (Herdr/tmux): `{cmd_prefix}/live-runner.sh run --name <slug> -- <cmd>`\n"
    f"- Stack detection: `{cmd_prefix}/detect-stack.sh`\n"
    f"- Hygiene check: `python3 {cmd_prefix}/check-hygiene.py .`\n"
    f"{end}\n"
)

if agents_md.is_file():
    existing = agents_md.read_text(encoding="utf-8")
    if begin in existing and end in existing:
        pre = existing.split(begin, 1)[0]
        post = existing.split(end, 1)[1].lstrip("\n")
        new_text = pre + block + ("\n" + post if post else "")
    else:
        sep = "\n\n" if existing and not existing.endswith("\n\n") else ""
        new_text = existing.rstrip("\n") + sep + block if existing.strip() else block
else:
    new_text = block

agents_md.write_text(new_text, encoding="utf-8")
PY
    say "  updated managed standards block in $AGENTS_MD"
  else
    {
      printf '<!-- BEGIN GENERIC-STANDARDS -->\n'
      cat "$TARGET/shared/standards-digest.md"
      printf '\n<!-- END GENERIC-STANDARDS -->\n'
    } >"$AGENTS_MD"
    say "  wrote $AGENTS_MD"
  fi
fi

say ""
if [ "$DRY_RUN" = 1 ]; then
  say "Dry run complete — nothing was changed."
else
  say "✅ Installed. Backups (if any): $BACKUP"
  say "Restart your LLM harness or reload skills to pick up the new components."
fi
