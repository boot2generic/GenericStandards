#!/usr/bin/env bash
#
# install.sh — install the GenericStandards General LLM project-lifecycle skill
# suite for any LLM workflow: local LLMs (vLLM / llama.cpp / Ollama),
# Antigravity (agy), Claude Code, Codex, OpenCode, Cursor, Herdr, and any
# AGENTS.md-compatible CLI or IDE harness.
#
# Installs:
#   skills/  : 11 general LLM skills (project-setup, project-plan, project-build,
#              project-update, project-maintain, project-debug, project-audit,
#              project-research, project-adopt, project-release, project-handoff)
#   agents/  : tasking-agent, coder-agent, testing-agent, user-agent, adversary-agent
#   shared/  : detect-stack.sh, check-python-standards.py, check-hygiene.py,
#              check-repo-standards.py, guard-command.py, scaffold-project.py,
#              live-runner.sh, safe-run.sh, run-gate.sh, stack-detection.md,
#              project-standards.md, standards-digest.md,
#              project-context.md (template; never overwritten)
#   settings : sets "includeCoAuthoredBy": false, "attribution": {"commit":"","pr":""},
#              and PreToolUse guard hook in settings.json (preserving keys & 0600 mode).
#   agents   : auto-detects installed harnesses in --user / --project mode and configures
#              Antigravity (agy), Claude Code (~/.claude), Codex (~/.codex), OpenCode
#              (~/.config/opencode), Cursor (~/.cursor/rules), ~/.agents/skills, and AGENTS.md.
#
# Modes:
#   --project [DIR]   Install into DIR/.standards/ and detected project harnesses (default).
#   --user            Install into ${XDG_DATA_HOME:-~/.local/share}/generic-standards/
#                     plus Antigravity plugin and every detected user-level agent harness.
#
# Options:
#   --targets LIST    Comma-separated targets: auto (default), all, or any subset of:
#                     standards,agents-md,agy,claude,codex,opencode,cursor,agents-dir
#   --no-telemetry    Also merge generic offline/privacy env kill-switches and
#   --local-llm       WebFetch/WebSearch deny into settings.json (alias of --no-telemetry).
#   --telemetry-only  Merge privacy/telemetry env kill-switches while allowing WebFetch/WebSearch.
#   --allow-web       Remove WebFetch and WebSearch from permissions.deny in settings.json.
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
  check-ci-parity.py
  guard-command.py
  scaffold-project.py
  live-runner.sh
  safe-run.sh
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
  check-ci-parity.py
  guard-command.py
  scaffold-project.py
  live-runner.sh
  safe-run.sh
  run-gate.sh
)
CONTEXT_FILE="project-context.md"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$SCRIPT_DIR"

# ----- defaults / arg parsing -----
MODE="project"
PROJECT_DIR="$(pwd)"
TARGETS_CSV="auto"
NO_TELEMETRY=0
ALLOW_WEB=0
ENABLE_HOOKS=1
FORCE=0
DRY_RUN=0

usage() { sed -n '2,39p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit "${1:-0}"; }

while [ $# -gt 0 ]; do
  case "$1" in
    --user)         MODE="user"; shift ;;
    --project)      MODE="project"; shift; if [ $# -gt 0 ] && [[ "$1" != -* ]]; then PROJECT_DIR="$1"; shift; fi ;;
    --targets)
      if [ $# -lt 2 ]; then
        echo "ERROR: --targets requires a comma-separated value" >&2
        usage 1
      fi
      TARGETS_CSV="$2"; shift 2 ;;
    --no-telemetry|--local-llm) NO_TELEMETRY=1; shift ;;
    --telemetry-only) NO_TELEMETRY=1; ALLOW_WEB=1; shift ;;
    --allow-web)    ALLOW_WEB=1; shift ;;
    --no-hooks)     ENABLE_HOOKS=0; shift ;;
    --force)        FORCE=1; shift ;;
    --dry-run)      DRY_RUN=1; shift ;;
    -h|--help)      usage 0 ;;
    *) echo "Unknown option: $1" >&2; usage 1 ;;
  esac
done

if [ "$MODE" = "user" ]; then
  DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
  TARGET="${DATA_HOME%/}/generic-standards"
  PROJ_ROOT=""
else
  PROJ_ROOT="${PROJECT_DIR%/}"
  TARGET="${PROJ_ROOT}/.standards"
fi

AGY_CFG_DIR="${AGY_CONFIG_DIR:-$HOME/.gemini/config}"
CLAUDE_CFG_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
CODEX_CFG_DIR="${CODEX_HOME:-$HOME/.codex}"
OPENCODE_CFG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/opencode"
CURSOR_CFG_DIR="$HOME/.cursor"
AGENTS_HOME_DIR="$HOME/.agents"

# ----- resolve --targets (auto / all / explicit CSV) -----
ACTIVE_TARGETS=","
add_target() {
  case "$ACTIVE_TARGETS" in
    *",$1,"*) ;;
    *) ACTIVE_TARGETS="${ACTIVE_TARGETS}$1," ;;
  esac
}
has_target() {
  case "$ACTIVE_TARGETS" in
    *",$1,"*) return 0 ;;
    *) return 1 ;;
  esac
}

IFS=',' read -r -a _REQ_TARGETS <<<"$TARGETS_CSV"
for _t in "${_REQ_TARGETS[@]}"; do
  case "$_t" in
    auto)
      add_target standards
      add_target agents-md
      add_target agy
      if [ "$MODE" = "user" ]; then
        if [ -d "$CLAUDE_CFG_DIR" ] || [ -x "$HOME/.local/bin/claude" ]; then
          add_target claude
        fi
        if [ -d "$CODEX_CFG_DIR" ] || [ -x "$HOME/.local/bin/codex" ]; then
          add_target codex
          add_target agents-dir
        fi
        if [ -d "$OPENCODE_CFG_DIR" ] || [ -x "$HOME/.local/bin/opencode" ]; then
          add_target opencode
        fi
        if [ -d "$CURSOR_CFG_DIR" ] || [ -x "$HOME/.local/bin/cursor" ]; then
          add_target cursor
        fi
        if [ -d "$AGENTS_HOME_DIR" ]; then
          add_target agents-dir
        fi
      else
        if [ -d "$PROJ_ROOT/.claude" ] || [ -f "$PROJ_ROOT/CLAUDE.md" ]; then
          add_target claude
        fi
        if [ -d "$PROJ_ROOT/.cursor" ]; then
          add_target cursor
        fi
      fi
      ;;
    all)
      add_target standards
      add_target agents-md
      add_target agy
      add_target claude
      add_target cursor
      if [ "$MODE" = "user" ]; then
        add_target codex
        add_target opencode
        add_target agents-dir
      fi
      ;;
    standards|agents-md|agy|claude|codex|opencode|cursor|agents-dir)
      add_target "$_t"
      ;;
    "")
      ;;
    *)
      echo "Unknown target: $_t" >&2
      usage 1
      ;;
  esac
done

RESOLVED_TARGETS="${ACTIVE_TARGETS#,}"
RESOLVED_TARGETS="${RESOLVED_TARGETS%,}"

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
say "  target:  $TARGET   (mode: $MODE, targets: $RESOLVED_TARGETS)"
[ "$DRY_RUN" = 1 ] && say "  *** DRY RUN — no changes will be made ***"
say ""

backup_path() {
  local base_dir="$1" backup_dir="$2" rel="$3"
  local full="$base_dir/$rel"
  [ -e "$full" ] || return 0
  run mkdir -p "$backup_dir/$(dirname "$rel")"
  run cp -R -- "$full" "$backup_dir/$rel"
  say "  backed up existing $rel"
}

install_item_to() {
  local src="$1" base_dir="$2" backup_dir="$3" rel="$4"
  local full="$base_dir/$rel"
  if [ -e "$full" ] && [ "$FORCE" != 1 ] && [ "$DRY_RUN" != 1 ]; then
    printf "  '%s' exists. Replace? [y/N] " "$rel"
    read -r ans </dev/tty || ans="n"
    case "$ans" in y|Y) ;; *) say "  skipped $rel"; return 0 ;; esac
  fi
  backup_path "$base_dir" "$backup_dir" "$rel"
  run mkdir -p "$(dirname "$full")"
  run rm -rf -- "$full"
  run cp -R -- "$src" "$full"
  say "  installed $rel"
}

sync_suite_skills_dir() {
  local src_skills="$1" dst_skills="$2" backup_dir="$3"
  run mkdir -p "$dst_skills"
  local s
  for s in "${SKILLS[@]}"; do
    [ -d "$src_skills/$s" ] || continue
    if [ -e "$dst_skills/$s" ]; then
      run mkdir -p "$backup_dir/skills"
      run cp -R -- "$dst_skills/$s" "$backup_dir/skills/$s"
    fi
    run rm -rf -- "$dst_skills/$s"
    run cp -R -- "$src_skills/$s" "$dst_skills/$s"
  done
  say "  synced ${#SKILLS[@]} skills into $dst_skills"
}

merge_settings_json() {
  local settings_path="$1" guard_cmd="$2" backup_dir="$3"
  if [ "$DRY_RUN" = 1 ]; then
    say "  [dry-run] merge includeCoAuthoredBy=false and attribution={commit:\"\",pr:\"\"} into $settings_path"
    [ "$ENABLE_HOOKS" = 1 ] && say "  [dry-run] merge PreToolUse guard hook into $settings_path"
    if [ "$NO_TELEMETRY" = 1 ] && [ "$ALLOW_WEB" = 1 ]; then
      say "  [dry-run] merge telemetry-only privacy env and allow WebFetch/WebSearch in $settings_path"
    elif [ "$NO_TELEMETRY" = 1 ]; then
      say "  [dry-run] merge offline/local-LLM privacy env + WebFetch/WebSearch deny into $settings_path"
    elif [ "$ALLOW_WEB" = 1 ]; then
      say "  [dry-run] allow WebFetch/WebSearch in $settings_path"
    fi
    return 0
  fi

  if [ -f "$settings_path" ]; then
    mkdir -p "$backup_dir"
    cp -- "$settings_path" "$backup_dir/settings.json"
    say "  backed up existing $settings_path"
  fi

  if command -v python3 >/dev/null 2>&1; then
    python3 - "$settings_path" "$NO_TELEMETRY" "$ENABLE_HOOKS" "$guard_cmd" "$ALLOW_WEB" <<'PY'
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
allow_web = sys.argv[5] == "1"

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
        "matcher": "Bash|Edit|MultiEdit|Write|NotebookEdit",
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
    if not allow_web:
        perms = data.setdefault("permissions", {})
        deny = set(perms.get("deny", []))
        deny.update(["WebFetch", "WebSearch"])
        perms["deny"] = sorted(deny)

if allow_web:
    perms = data.get("permissions")
    if isinstance(perms, dict) and isinstance(perms.get("deny"), list):
        deny = set(perms.get("deny", []))
        deny.discard("WebFetch")
        deny.discard("WebSearch")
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
    say "  updated $settings_path (includeCoAuthoredBy=false, attribution cleared, mode preserved)"
  else
    mkdir -p "$(dirname "$settings_path")"
    if [ ! -f "$settings_path" ]; then
      printf '{\n  "includeCoAuthoredBy": false,\n  "attribution": {\n    "commit": "",\n    "pr": ""\n  }\n}\n' >"$settings_path"
      chmod 0600 "$settings_path"
      say "  created $settings_path"
    elif command -v jq >/dev/null 2>&1; then
      local tmp
      tmp="$(mktemp)"
      if jq '.includeCoAuthoredBy = false | .attribution = ((.attribution // {}) + {"commit": "", "pr": ""})' "$settings_path" >"$tmp" 2>/dev/null && [ -s "$tmp" ]; then
        mv "$tmp" "$settings_path"
        say "  merged attribution rules into $settings_path (via jq)"
      else
        rm -f "$tmp"
        say "  WARN: could not merge $settings_path via jq"
      fi
    else
      say "  WARN: could not merge $settings_path automatically (no python3/jq)."
    fi
  fi
}

write_managed_markdown() {
  local md_path="$1" digest_path="$2" cmd_prefix="$3"
  if [ "$DRY_RUN" = 1 ]; then
    say "  [dry-run] update managed standards block in $md_path"
    return 0
  fi
  mkdir -p "$(dirname "$md_path")"
  if command -v python3 >/dev/null 2>&1; then
    python3 - "$md_path" "$digest_path" "$cmd_prefix" <<'PY'
import sys
from pathlib import Path

md_path = Path(sys.argv[1])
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
    f"- Bounded anti-OOM runner & admission check: `{cmd_prefix}/safe-run.sh [--mem 2G --timeout 600 -- <cmd> | check]`\n"
    f"- Live visible test/view runner (Herdr/tmux): `{cmd_prefix}/live-runner.sh run --name <slug> -- <cmd>`\n"
    f"- Stack detection: `{cmd_prefix}/detect-stack.sh`\n"
    f"- Hygiene check: `python3 {cmd_prefix}/check-hygiene.py .`\n"
    f"{end}\n"
)

if md_path.is_file():
    existing = md_path.read_text(encoding="utf-8")
    if begin in existing and end in existing:
        pre = existing.split(begin, 1)[0]
        post = existing.split(end, 1)[1].lstrip("\n")
        new_text = pre + block + ("\n" + post if post else "")
    else:
        sep = "\n\n" if existing and not existing.endswith("\n\n") else ""
        new_text = existing.rstrip("\n") + sep + block if existing.strip() else block
else:
    new_text = block

md_path.write_text(new_text, encoding="utf-8")
PY
    say "  updated managed standards block in $md_path"
  else
    {
      printf '<!-- BEGIN GENERIC-STANDARDS -->\n'
      cat "$digest_path"
      printf '\n<!-- END GENERIC-STANDARDS -->\n'
    } >"$md_path"
    say "  wrote $md_path"
  fi
}

# ----- Canonical general LLM standards target (hosts shared/ scripts and rewritten skills) -----
if has_target standards || has_target agy || has_target agents-md || has_target claude || has_target codex || has_target opencode || has_target cursor || has_target agents-dir; then
  run mkdir -p "$TARGET/skills" "$TARGET/agents" "$TARGET/shared"

  say "Skills:"
  for s in "${SKILLS[@]}"; do
    [ -d "$SRC/skills/$s" ] || { say "  WARN: source skill missing: $s"; continue; }
    install_item_to "$SRC/skills/$s" "$TARGET" "$BACKUP" "skills/$s"
  done

  say "Agents:"
  for a in "${AGENTS[@]}"; do
    [ -f "$SRC/agents/$a.md" ] || { say "  WARN: source agent missing: $a"; continue; }
    install_item_to "$SRC/agents/$a.md" "$TARGET" "$BACKUP" "agents/$a.md"
  done

  say "Shared:"
  for f in "${SHARED_FILES[@]}"; do
    [ -f "$SRC/shared/$f" ] || { say "  WARN: source shared file missing: $f"; continue; }
    install_item_to "$SRC/shared/$f" "$TARGET" "$BACKUP" "shared/$f"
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

# ----- settings.json (canonical target) -----
if has_target standards; then
  if [ "$MODE" = "user" ]; then
    GUARD_CMD="python3 \"$TARGET/shared/guard-command.py\""
  else
    GUARD_CMD="python3 .standards/shared/guard-command.py"
  fi
  say ""
  _SETTINGS_DESC="human-only attribution"
  [ "$ENABLE_HOOKS" = 1 ] && _SETTINGS_DESC="${_SETTINGS_DESC} + PreToolUse guard"
  if [ "$NO_TELEMETRY" = 1 ] && [ "$ALLOW_WEB" = 1 ]; then
    _SETTINGS_DESC="${_SETTINGS_DESC} + telemetry-only privacy"
  elif [ "$NO_TELEMETRY" = 1 ]; then
    _SETTINGS_DESC="${_SETTINGS_DESC} + offline/local-LLM privacy"
  elif [ "$ALLOW_WEB" = 1 ]; then
    _SETTINGS_DESC="${_SETTINGS_DESC} + allow-web"
  fi
  say "Settings (${_SETTINGS_DESC}):"
  merge_settings_json "$TARGET/settings.json" "$GUARD_CMD" "$BACKUP"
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
    if command -v python3 >/dev/null 2>&1; then
      python3 - "$file" "$ABS_SHARED" "$ABS_AGENTS" <<'PY'
import sys
from pathlib import Path

p = Path(sys.argv[1])
txt = p.read_text(encoding="utf-8")
txt = txt.replace(".standards/shared/", sys.argv[2]).replace(".standards/agents/", sys.argv[3])
p.write_text(txt, encoding="utf-8")
PY
    else
      local tmp esc_s esc_a
      tmp="$(mktemp)"
      esc_s="${ABS_SHARED//\\/\\\\}"; esc_s="${esc_s//&/\\&}"; esc_s="${esc_s//#/\\#}"
      esc_a="${ABS_AGENTS//\\/\\\\}"; esc_a="${esc_a//&/\\&}"; esc_a="${esc_a//#/\\#}"
      sed \
        -e "s#\.standards/shared/#${esc_s}#g" \
        -e "s#\.standards/agents/#${esc_a}#g" \
        "$file" > "$tmp" && mv "$tmp" "$file"
    fi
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
            "matcher": "run_command|edit_file|write_file|write_to_file|replace_file_content|multi_replace_file_content|edit_notebook",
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
      printf '{\n  "name": "generic-standards",\n  "version": "1.3.0",\n  "description": "Portable general LLM skills, deterministic quality gate, live runner, guard hooks, and standards."\n}\n' >"$AGY_PLUGIN/plugin.json"

      if [ "$ENABLE_HOOKS" = 1 ]; then
        python3 - "$AGY_PLUGIN/hooks.json" "$TARGET/shared/guard-command.py" <<'PY'
import json
import sys
from pathlib import Path

out = {
    "generic-standards-guard": {
        "PreToolUse": [
            {
                "matcher": "run_command|edit_file|write_file|write_to_file|replace_file_content|multi_replace_file_content|edit_notebook",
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
- Bounded anti-OOM command runner & host memory check: \`$TARGET/shared/safe-run.sh [check | --mem SIZE --timeout SEC -- <cmd>]\`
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

# ----- Claude Code target (auto-detected when ~/.claude or project .claude exists) -----
if has_target claude; then
  say ""
  say "Claude Code:"
  if [ "$MODE" = "user" ]; then
    CLAUDE_DIR="$CLAUDE_CFG_DIR"
    CLAUDE_BACKUP="$CLAUDE_DIR/.skill-backups/$TS"
    CLAUDE_GUARD_CMD="python3 \"$TARGET/shared/guard-command.py\""
    CLAUDE_MD="$CLAUDE_DIR/CLAUDE.md"
    CLAUDE_CMD_PREFIX="$TARGET/shared"
  else
    CLAUDE_DIR="${PROJ_ROOT}/.claude"
    CLAUDE_BACKUP="$CLAUDE_DIR/.skill-backups/$TS"
    CLAUDE_GUARD_CMD='python3 "${CLAUDE_PROJECT_DIR:-.}/.standards/shared/guard-command.py"'
    CLAUDE_MD="${PROJ_ROOT}/CLAUDE.md"
    CLAUDE_CMD_PREFIX=".standards/shared"
  fi
  run mkdir -p "$CLAUDE_DIR/skills" "$CLAUDE_DIR/agents"
  sync_suite_skills_dir "$TARGET/skills" "$CLAUDE_DIR/skills" "$CLAUDE_BACKUP"
  for a in "${AGENTS[@]}"; do
    [ -f "$TARGET/agents/$a.md" ] || continue
    if [ -e "$CLAUDE_DIR/agents/$a.md" ]; then
      run mkdir -p "$CLAUDE_BACKUP/agents"
      run cp -- "$CLAUDE_DIR/agents/$a.md" "$CLAUDE_BACKUP/agents/$a.md"
    fi
    run cp -- "$TARGET/agents/$a.md" "$CLAUDE_DIR/agents/$a.md"
  done
  say "  synced ${#AGENTS[@]} agents into $CLAUDE_DIR/agents"
  if [ "$MODE" = "user" ]; then
    run mkdir -p "$CLAUDE_DIR/shared"
    for f in "${SHARED_FILES[@]}"; do
      [ -f "$TARGET/shared/$f" ] || continue
      if [ -e "$CLAUDE_DIR/shared/$f" ]; then
        run mkdir -p "$CLAUDE_BACKUP/shared"
        run cp -- "$CLAUDE_DIR/shared/$f" "$CLAUDE_BACKUP/shared/$f"
      fi
      run cp -- "$TARGET/shared/$f" "$CLAUDE_DIR/shared/$f"
    done
    if [ ! -e "$CLAUDE_DIR/shared/$CONTEXT_FILE" ] && [ -f "$TARGET/shared/$CONTEXT_FILE" ]; then
      run cp -- "$TARGET/shared/$CONTEXT_FILE" "$CLAUDE_DIR/shared/$CONTEXT_FILE"
    fi
    for ex in "${EXEC_SHARED[@]}"; do
      [ "$DRY_RUN" = 1 ] || [ -f "$CLAUDE_DIR/shared/$ex" ] && run chmod +x "$CLAUDE_DIR/shared/$ex"
    done
    say "  synced shared scripts & standards into $CLAUDE_DIR/shared"
  fi
  merge_settings_json "$CLAUDE_DIR/settings.json" "$CLAUDE_GUARD_CMD" "$CLAUDE_BACKUP"
  write_managed_markdown "$CLAUDE_MD" "$TARGET/shared/standards-digest.md" "$CLAUDE_CMD_PREFIX"
fi

# ----- Codex CLI target (user mode) -----
if has_target codex && [ "$MODE" = "user" ]; then
  say ""
  say "Codex CLI ($CODEX_CFG_DIR):"
  write_managed_markdown "$CODEX_CFG_DIR/AGENTS.md" "$TARGET/shared/standards-digest.md" "$TARGET/shared"
fi

# ----- OpenCode CLI target (user mode) -----
if has_target opencode && [ "$MODE" = "user" ]; then
  say ""
  say "OpenCode ($OPENCODE_CFG_DIR):"
  write_managed_markdown "$OPENCODE_CFG_DIR/AGENTS.md" "$TARGET/shared/standards-digest.md" "$TARGET/shared"
  sync_suite_skills_dir "$TARGET/skills" "$OPENCODE_CFG_DIR/skills" "$OPENCODE_CFG_DIR/.skill-backups/$TS"
fi

# ----- Shared ~/.agents/skills directory (user mode) -----
if has_target agents-dir && [ "$MODE" = "user" ]; then
  say ""
  say "Shared ~/.agents/skills ($AGENTS_HOME_DIR):"
  sync_suite_skills_dir "$TARGET/skills" "$AGENTS_HOME_DIR/skills" "$AGENTS_HOME_DIR/.skill-backups/$TS"
fi

# ----- Cursor rules target (.cursor/rules/generic-standards.mdc) -----
if has_target cursor; then
  say ""
  say "Cursor rules:"
  if [ "$MODE" = "user" ]; then
    CURSOR_RULE="${CURSOR_CFG_DIR}/rules/generic-standards.mdc"
    CURSOR_CMD_PREFIX="$TARGET/shared"
  else
    CURSOR_RULE="${PROJ_ROOT}/.cursor/rules/generic-standards.mdc"
    CURSOR_CMD_PREFIX=".standards/shared"
  fi
  if [ "$DRY_RUN" = 1 ]; then
    say "  [dry-run] write $CURSOR_RULE"
  else
    mkdir -p "$(dirname "$CURSOR_RULE")"
    {
      cat <<'FRONTMATTER'
---
description: GenericStandards engineering, Boil-the-Lake completeness, No-Cheat intent integrity, and hygiene rules
alwaysApply: true
---

FRONTMATTER
      cat "$TARGET/shared/standards-digest.md"
      cat <<EOF

### Suite Commands
- Full validation gate: \`$CURSOR_CMD_PREFIX/run-gate.sh [--live tab|pane|auto]\`
- Bounded anti-OOM runner & admission check: \`$CURSOR_CMD_PREFIX/safe-run.sh [--mem 2G --timeout 600 -- <cmd> | check]\`
- Live visible runner: \`$CURSOR_CMD_PREFIX/live-runner.sh run --name <slug> -- <cmd>\`
- Stack detection: \`$CURSOR_CMD_PREFIX/detect-stack.sh\`
- Hygiene check: \`python3 $CURSOR_CMD_PREFIX/check-hygiene.py .\`
EOF
    } >"$CURSOR_RULE"
    say "  wrote $CURSOR_RULE"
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
  write_managed_markdown "$AGENTS_MD" "$TARGET/shared/standards-digest.md" "$CMD_PREFIX"
fi

say ""
if [ "$DRY_RUN" = 1 ]; then
  say "Dry run complete — nothing was changed."
else
  say "✅ Installed ($RESOLVED_TARGETS). Backups (if any): $BACKUP"
  say "Restart your LLM harness or reload skills to pick up the new components."
fi
