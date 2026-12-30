#!/usr/bin/env bash
# Tests for install.sh — zero .claude in repo, self-install guard, project install,
# dry-run, context-file preservation, user-mode absolute-path rewrite, and agy plugin.

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INSTALL="$REPO/install.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

PASS=0
FAIL=0

ok()   { echo "ok: $1"; PASS=$((PASS+1)); }
fail() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

# --- suite repo itself contains NO .claude directory ---
[ ! -e "$REPO/.claude" ] \
  && ok "suite repo has no .claude directory" \
  || fail "suite repo still contains .claude"

# --- refuses to install into its own source directory ---
if (cd "$REPO" && bash "$INSTALL" --project . >/dev/null 2>&1); then
  fail "self-install should be refused"
else
  ok "self-install refused"
fi
[ -d "$REPO/skills/project-setup" ] \
  && ok "source intact after refused self-install" \
  || fail "source damaged by refused self-install"

# --- dry-run changes nothing ---
DRY="$WORK/dry"; mkdir -p "$DRY"
bash "$INSTALL" --project "$DRY" --dry-run >/dev/null
[ -e "$DRY/.standards" ] || [ -e "$DRY/.agents" ] || [ -e "$DRY/AGENTS.md" ] || [ -e "$DRY/.claude" ] \
  && fail "dry-run created files" \
  || ok "dry-run makes no changes"

# --- fresh project install lands everything under .standards/ (never .claude/) ---
PROJ="$WORK/proj"; mkdir -p "$PROJ"
bash "$INSTALL" --project "$PROJ" >/dev/null
[ ! -e "$PROJ/.claude" ] \
  && ok "project install creates no .claude directory" \
  || fail "project install unexpectedly created .claude"
MISSING=""
for p in \
  skills/project-setup/SKILL.md skills/project-plan/SKILL.md \
  skills/project-update/SKILL.md skills/project-maintain/SKILL.md \
  skills/project-build/SKILL.md skills/project-debug/SKILL.md \
  skills/project-audit/SKILL.md skills/project-research/SKILL.md \
  skills/project-adopt/SKILL.md skills/project-release/SKILL.md \
  skills/project-handoff/SKILL.md \
  agents/tasking-agent.md agents/coder-agent.md agents/testing-agent.md \
  agents/user-agent.md agents/adversary-agent.md \
  shared/detect-stack.sh shared/check-python-standards.py shared/check-hygiene.py \
  shared/check-repo-standards.py shared/guard-command.py shared/scaffold-project.py \
  shared/live-runner.sh shared/run-gate.sh \
  shared/stack-detection.md shared/project-standards.md \
  shared/standards-digest.md shared/project-context.md; do
  [ -e "$PROJ/.standards/$p" ] || MISSING="$MISSING $p"
done
[ -z "$MISSING" ] && ok "project install: all 11 skills, 5 agents, and shared files present" \
  || fail "project install missing:$MISSING"
EXEC_BAD=""
for ex in detect-stack.sh check-python-standards.py check-hygiene.py check-repo-standards.py guard-command.py scaffold-project.py live-runner.sh run-gate.sh; do
  [ -x "$PROJ/.standards/shared/$ex" ] || EXEC_BAD="$EXEC_BAD $ex"
done
[ -z "$EXEC_BAD" ] \
  && ok "all 8 shared scripts executable" || fail "shared scripts not executable:$EXEC_BAD"
[ -f "$PROJ/.agents/skills.json" ] && grep -q '".standards/skills"' "$PROJ/.agents/skills.json" \
  && ok "project install: .agents/skills.json registers .standards/skills" \
  || fail "project install: .agents/skills.json missing or invalid"
[ -f "$PROJ/.agents/hooks.json" ] && grep -q 'guard-command.py' "$PROJ/.agents/hooks.json" \
  && ok "project install: .agents/hooks.json registers PreToolUse guard" \
  || fail "project install: .agents/hooks.json missing or invalid"
[ -f "$PROJ/AGENTS.md" ] && grep -q 'BEGIN GENERIC-STANDARDS' "$PROJ/AGENTS.md" \
  && ok "project install: AGENTS.md managed block written" \
  || fail "project install: AGENTS.md missing"

# --- reinstall (--force) preserves a populated project-context.md ---
echo "populated by a build run" >"$PROJ/.standards/shared/project-context.md"
bash "$INSTALL" --project "$PROJ" --force >/dev/null
grep -q "populated by a build run" "$PROJ/.standards/shared/project-context.md" \
  && ok "project-context.md never overwritten" \
  || fail "project-context.md was clobbered on reinstall"
[ -d "$PROJ/.standards/.skill-backups" ] \
  && ok "reinstall backed up existing components" \
  || fail "no backup created on reinstall"

# --- user-mode install lands in ~/.local/share/generic-standards and rewrites refs ---
USERHOME="$WORK/userhome"; mkdir -p "$USERHOME"
USER_DATA="$USERHOME/.local/share/generic-standards"
HOME="$USERHOME" XDG_DATA_HOME="$USERHOME/.local/share" bash "$INSTALL" --user >/dev/null
[ ! -e "$USERHOME/.claude" ] \
  && ok "user install creates no ~/.claude directory" \
  || fail "user install unexpectedly created ~/.claude"
grep -q "$USER_DATA/shared/standards-digest.md" \
  "$USER_DATA/skills/project-build/SKILL.md" \
  && ok "user mode: refs rewritten to absolute" \
  || fail "user mode: absolute rewrite missing"
LEFT="$(grep -rn '\.standards/shared/' "$USER_DATA/skills" "$USER_DATA/agents" \
  | grep -vc "$USER_DATA/shared/" || true)"
[ "$LEFT" = 0 ] && ok "user mode: no relative refs left" \
  || fail "user mode: $LEFT relative refs remain"

# --- git attribution: installer sets includeCoAuthoredBy: false ---
grep -q '"includeCoAuthoredBy"[[:space:]]*:[[:space:]]*false' "$PROJ/.standards/settings.json" 2>/dev/null \
  && ok "project install: settings.json sets includeCoAuthoredBy false" \
  || fail "project install: includeCoAuthoredBy not set"
grep -q '"includeCoAuthoredBy"[[:space:]]*:[[:space:]]*false' "$USER_DATA/settings.json" 2>/dev/null \
  && ok "user install: settings.json sets includeCoAuthoredBy false" \
  || fail "user install: includeCoAuthoredBy not set"

# dry-run must not create settings.json either
[ -e "$DRY/.standards/settings.json" ] \
  && fail "dry-run created settings.json" \
  || ok "dry-run writes no settings.json"

# merging into existing settings preserves the other keys
MERGE="$WORK/merge"; mkdir -p "$MERGE/.standards"
printf '{\n  "model": "local-default",\n  "includeCoAuthoredBy": true\n}\n' >"$MERGE/.standards/settings.json"
bash "$INSTALL" --project "$MERGE" >/dev/null
if grep -q '"includeCoAuthoredBy"[[:space:]]*:[[:space:]]*false' "$MERGE/.standards/settings.json" \
   && grep -q '"model"' "$MERGE/.standards/settings.json"; then
  ok "merge: flipped includeCoAuthoredBy, kept existing keys"
else
  fail "merge: settings.json not merged correctly"
  cat "$MERGE/.standards/settings.json"
fi
[ -n "$(find "$MERGE/.standards/.skill-backups" -name 'settings.json' 2>/dev/null)" ] \
  && ok "merge: existing settings.json backed up" \
  || fail "merge: no backup of settings.json"
if python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$MERGE/.standards/settings.json" 2>/dev/null; then
  ok "merge: settings.json is still valid JSON"
else
  fail "merge: settings.json is not valid JSON"
fi

# --- project path with spaces and apostrophe (proves zero eval hazard) ---
WEIRD="$WORK/proj's dir"; mkdir -p "$WEIRD"
printf '# Custom Notes\nKeep me!\n' >"$WEIRD/AGENTS.md"
bash "$INSTALL" --project "$WEIRD" --force >/dev/null
if [ -x "$WEIRD/.standards/shared/run-gate.sh" ] \
   && grep -q 'Keep me!' "$WEIRD/AGENTS.md" \
   && grep -q 'BEGIN GENERIC-STANDARDS' "$WEIRD/AGENTS.md"; then
  ok "spaces+apostrophe path installs cleanly and preserves AGENTS.md user notes"
else
  fail "spaces+apostrophe path or AGENTS.md merge failed"
fi

# --- settings.json preserves 0600 mode, sets attribution, deduplicates hooks, and supports --no-telemetry ---
SEC="$WORK/sec"; mkdir -p "$SEC/.standards"
printf '{\n  "env": {"LLM_BASE_URL": "http://127.0.0.1:8000/"}\n}\n' >"$SEC/.standards/settings.json"
chmod 0600 "$SEC/.standards/settings.json"
bash "$INSTALL" --project "$SEC" --no-telemetry --force >/dev/null
bash "$INSTALL" --project "$SEC" --no-telemetry --force >/dev/null
SEC_MODE="$(stat -c '%a' "$SEC/.standards/settings.json")"
if [ "$SEC_MODE" = "600" ] \
   && python3 - "$SEC/.standards/settings.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d["includeCoAuthoredBy"] is False
assert d["attribution"] == {"commit": "", "pr": ""}
assert d["env"]["LLM_BASE_URL"] == "http://127.0.0.1:8000/"
assert d["env"]["DO_NOT_TRACK"] == "1"
assert "WebFetch" in d["permissions"]["deny"]
pre = d["hooks"]["PreToolUse"]
guard_entries = [g for g in pre if any("guard-command.py" in h.get("command", "") for h in g.get("hooks", []))]
assert len(guard_entries) == 1, f"expected 1 deduplicated guard hook, got {len(guard_entries)}"
PY
then
  ok "settings.json preserves 0600 mode + deduplicates PreToolUse hook + --no-telemetry"
else
  fail "settings.json mode ($SEC_MODE) or hook/--no-telemetry merge failed"
fi

# --- user mode installs Antigravity plugin (11 skills + 1 rule + hooks.json) & validates --strict ---
AGY_PLUGIN="$USERHOME/.gemini/config/plugins/generic-standards"
if [ -f "$AGY_PLUGIN/plugin.json" ] && [ -f "$AGY_PLUGIN/rules/AGENTS.md" ] \
   && [ -f "$AGY_PLUGIN/hooks.json" ] \
   && [ -f "$AGY_PLUGIN/skills/project-build/SKILL.md" ] \
   && [ -f "$AGY_PLUGIN/skills/project-debug/SKILL.md" ] \
   && [ -f "$AGY_PLUGIN/skills/project-handoff/SKILL.md" ]; then
  ok "user mode: Antigravity plugin staged with 11 skills + rules + hooks.json"
else
  fail "user mode: Antigravity plugin missing files"
fi
AGY_BIN="$(command -v agy 2>/dev/null || ([ -x "$HOME/.local/bin/agy" ] && echo "$HOME/.local/bin/agy") || true)"
if [ -n "$AGY_BIN" ]; then
  if "$AGY_BIN" plugin validate --strict "$AGY_PLUGIN" >/dev/null 2>&1; then
    ok "user mode: agy plugin validate --strict passed"
  else
    fail "user mode: agy plugin validate --strict failed"
    "$AGY_BIN" plugin validate --strict "$AGY_PLUGIN" || true
  fi
fi

# --- no skill or agent hand-writes AI attribution ---
BADATTR="$(grep -rniE 'co-authored-by:[[:space:]]*(claude|copilot|cursor|codex|gpt|ai assistant|llm)|generated with \[?(claude|ai assistant)' \
  "$REPO/skills" "$REPO/agents" 2>/dev/null \
  | grep -viE 'never|no |not |without|forbidden|strip|trailer is ever added|neither' || true)"
if [ -z "$BADATTR" ]; then
  ok "no skill/agent instructs AI attribution"
else
  fail "skill/agent contains AI attribution instruction"
  echo "$BADATTR"
fi

# --- Completeness Mandate propagated to AGENTS.md and Antigravity plugin rules ---
if grep -q "Completeness mandate" "$PROJ/AGENTS.md" \
   && grep -q "RS105" "$PROJ/AGENTS.md" \
   && grep -q "PS114" "$PROJ/AGENTS.md" \
   && grep -q "Completeness mandate" "$AGY_PLUGIN/rules/AGENTS.md"; then
  ok "Completeness Mandate (RS105/PS114) propagated to project AGENTS.md and Antigravity rules"
else
  fail "Completeness Mandate missing from installed AGENTS.md or Antigravity rules"
fi

# --- multi-agent auto-detection in --user mode (claude, codex, opencode, cursor, .agents, agy) ---
MA_HOME="$WORK/multi-agent-home"
mkdir -p "$MA_HOME/.claude" "$MA_HOME/.codex" "$MA_HOME/.config/opencode" "$MA_HOME/.cursor"
printf '{\n  "model": "local-llm",\n  "includeCoAuthoredBy": true\n}\n' >"$MA_HOME/.claude/settings.json"
chmod 0600 "$MA_HOME/.claude/settings.json"
printf '# My Claude Notes\nKeep Claude note!\n' >"$MA_HOME/.claude/CLAUDE.md"
HOME="$MA_HOME" XDG_DATA_HOME="$MA_HOME/.local/share" XDG_CONFIG_HOME="$MA_HOME/.config" \
  bash "$INSTALL" --user --no-telemetry --force >/dev/null
HOME="$MA_HOME" XDG_DATA_HOME="$MA_HOME/.local/share" XDG_CONFIG_HOME="$MA_HOME/.config" \
  bash "$INSTALL" --user --no-telemetry --force >/dev/null

MA_DATA="$MA_HOME/.local/share/generic-standards"
CLAUDE_MODE="$(stat -c '%a' "$MA_HOME/.claude/settings.json")"
if [ -f "$MA_HOME/.claude/skills/project-build/SKILL.md" ] \
   && grep -q "$MA_DATA/shared/standards-digest.md" "$MA_HOME/.claude/skills/project-build/SKILL.md" \
   && [ -f "$MA_HOME/.claude/agents/coder-agent.md" ] \
   && [ -x "$MA_HOME/.claude/shared/run-gate.sh" ] \
   && [ "$CLAUDE_MODE" = "600" ] \
   && grep -q 'Keep Claude note!' "$MA_HOME/.claude/CLAUDE.md" \
   && grep -q 'BEGIN GENERIC-STANDARDS' "$MA_HOME/.claude/CLAUDE.md" \
   && grep -q 'Completeness mandate' "$MA_HOME/.claude/CLAUDE.md" \
   && python3 - "$MA_HOME/.claude/settings.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d["model"] == "local-llm"
assert d["includeCoAuthoredBy"] is False
assert d["attribution"] == {"commit": "", "pr": ""}
assert d["env"]["DO_NOT_TRACK"] == "1"
pre = d["hooks"]["PreToolUse"]
guards = [g for g in pre if any("guard-command.py" in h.get("command", "") for h in g.get("hooks", []))]
assert len(guards) == 1
PY
then
  ok "user mode auto-detects Claude Code (~/.claude skills/agents/shared/CLAUDE.md/settings.json)"
else
  fail "user mode Claude Code auto-detection failed (mode=$CLAUDE_MODE)"
fi

if grep -q 'Completeness mandate' "$MA_HOME/.codex/AGENTS.md" \
   && [ -f "$MA_HOME/.agents/skills/project-build/SKILL.md" ] \
   && grep -q 'Completeness mandate' "$MA_HOME/.config/opencode/AGENTS.md" \
   && [ -f "$MA_HOME/.config/opencode/skills/project-build/SKILL.md" ] \
   && grep -q 'alwaysApply: true' "$MA_HOME/.cursor/rules/generic-standards.mdc" \
   && grep -q 'Completeness mandate' "$MA_HOME/.cursor/rules/generic-standards.mdc" \
   && [ -f "$MA_HOME/.gemini/config/plugins/generic-standards/plugin.json" ]; then
  ok "user mode auto-detects Codex, OpenCode, Cursor, ~/.agents/skills, and Antigravity"
else
  fail "user mode Codex/OpenCode/Cursor/.agents/agy auto-detection failed"
fi

# --- multi-agent auto-detection in --project mode (.claude + .cursor) ---
MA_PROJ="$WORK/multi-agent-proj"
mkdir -p "$MA_PROJ/.claude" "$MA_PROJ/.cursor"
bash "$INSTALL" --project "$MA_PROJ" --force >/dev/null
if [ -f "$MA_PROJ/.claude/skills/project-build/SKILL.md" ] \
   && [ -f "$MA_PROJ/.claude/agents/coder-agent.md" ] \
   && grep -q '"includeCoAuthoredBy"[[:space:]]*:[[:space:]]*false' "$MA_PROJ/.claude/settings.json" \
   && grep -q 'Completeness mandate' "$MA_PROJ/CLAUDE.md" \
   && grep -q 'alwaysApply: true' "$MA_PROJ/.cursor/rules/generic-standards.mdc"; then
  ok "project mode auto-detects existing .claude and .cursor harnesses"
else
  fail "project mode .claude/.cursor auto-detection failed"
fi

echo
echo "install: $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
