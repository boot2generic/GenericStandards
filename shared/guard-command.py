#!/usr/bin/env python3
"""Multi-harness PreToolUse guard hook for general LLM coding agents.

Mechanically enforces three core GenericStandards rules before tool execution:
  1. Never run mutating git commands, AI attribution overrides, or destructive
     shell footguns (rm -rf /, curl|sh).
  2. Never modify or delete existing test assertions without explicit user
     approval (creating new test files or purely appending tests is allowed).
  3. No-Cheat referee protection: never tamper with installed `.standards/shared/`
     gate scripts, and require explicit user approval before weakening existing
     linter or type-checker configuration files.

Auto-detects harness payload format on stdin:
  - Antigravity / toolCall JSON (`toolCall` key): writes strict protojson
    decision (`allow`, `ask`, `deny`) on stdout and exits 0.
  - CLI hook JSON (`tool_name` key): exits 0 silently on allow; writes
    `hookSpecificOutput` JSON on stdout (exits 0 on ask, exits 2 + stderr on
    deny).

Emergency human bypass: set `GENERIC_STANDARDS_GUARD_OFF=1` in the hook's own
parent environment (inline `GENERIC_STANDARDS_GUARD_OFF=1 <cmd>` inside a shell
command string is NOT honored).
"""

import json
import os
import re
import shlex
import sys
from pathlib import Path

MUTATING_GIT = {
    "init", "clone", "add", "stage", "commit", "push", "pull", "fetch",
    "merge", "rebase", "reset", "checkout", "switch", "restore", "clean",
    "cherry-pick", "revert", "stash", "tag", "rm", "mv", "am", "apply",
    "bisect", "notes", "replace", "filter-branch", "worktree",
}

GIT_FLAGS_WITH_ARG = {
    "-C", "-c", "--git-dir", "--work-tree", "--namespace", "--super-prefix",
    "--config-env",
}

BRANCH_MUTATE_FLAGS = {
    "-d", "-D", "-m", "-M", "-c", "-C", "-f", "-u",
    "--delete", "--move", "--copy", "--force", "--set-upstream-to",
    "--unset-upstream",
}

ATTR_OVERRIDE_RE = re.compile(
    r"\b(?:GIT_AUTHOR_NAME|GIT_AUTHOR_EMAIL|GIT_COMMITTER_NAME|GIT_COMMITTER_EMAIL)="
    r"|--author="
    r"|Co-Authored-By:\s*[^\n]*(?:Claude|Anthropic|Copilot|Cursor|Codex|Gemini|Antigravity|GPT|AI Assistant|LLM)",  # hygiene: ignore
    re.IGNORECASE,
)

CURL_PIPE_SH_RE = re.compile(
    r"\b(?:curl|wget)\b[^|\n]*\|\s*(?:sudo\s+)?(?:ba|z|da)?sh\b",
    re.IGNORECASE,
)

RM_ROOT_RE = re.compile(
    r"\brm\s+-[A-Za-z]*(?:r[A-Za-z]*f|f[A-Za-z]*r)[A-Za-z]*\s+"
    r"(?:/(?:\*|\s|$)|~(?:/|\s|$)|\$HOME(?:/|\s|$)|\$\{HOME\}(?:/|\s|$))"
)

SEGMENT_SPLIT_RE = re.compile(r"(?:&&|\|\||[;\n|]|`|\$\()")
ENV_ASSIGN_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=")

GATE_CONFIG_FILES = {
    "ruff.toml", ".ruff.toml", "mypy.ini", ".mypy.ini", ".flake8",
    ".golangci.yml", ".golangci.yaml", "tsconfig.json",
    "eslint.config.js", "eslint.config.mjs", "eslint.config.ts",
    ".eslintrc", ".eslintrc.json", ".eslintrc.js", ".eslintrc.cjs",
    ".eslintrc.yml",
}


def is_installed_referee(target: Path) -> bool:
    """Return True if path targets an installed .standards/shared/ gate script."""
    parts = target.parts
    return any(
        parts[i:i + 2] == (".standards", "shared")
        for i in range(len(parts) - 1)
    )


def parse_git_reason(tokens: list[str]) -> str | None:
    """Inspect a git argv list and return a deny reason if it mutates git."""
    idx = 1
    while idx < len(tokens):
        tok = tokens[idx]
        if tok in GIT_FLAGS_WITH_ARG:
            idx += 2
            continue
        if tok.startswith("-"):
            idx += 1
            continue
        sub = tok
        rest = tokens[idx + 1:]
        if sub in MUTATING_GIT:
            return f"Mutating git command 'git {sub}' blocked by GenericStandards (git belongs to the user)."
        if sub == "submodule" and rest and rest[0] != "status":
            return f"Mutating git command 'git submodule {rest[0]}' blocked by GenericStandards."
        if sub == "branch" and any(flag in BRANCH_MUTATE_FLAGS for flag in rest):
            return "Mutating 'git branch' flag blocked by GenericStandards."
        if sub == "remote" and rest and rest[0] in {"add", "remove", "rm", "rename", "set-url", "prune"}:
            return f"Mutating 'git remote {rest[0]}' blocked by GenericStandards."
        if sub == "config" and not any(f in {"--get", "--get-all", "--list", "-l", "--show-origin"} for f in rest):
            if len([r for r in rest if not r.startswith("-")]) >= 2:
                return "Mutating 'git config' write blocked by GenericStandards."
        return None
    return None


def check_shell_command(cmd: str) -> tuple[str, str]:
    """Return (decision, reason) for a shell command string."""
    if ATTR_OVERRIDE_RE.search(cmd):
        return ("deny", "AI git attribution / author override blocked by GenericStandards.")
    if CURL_PIPE_SH_RE.search(cmd):
        return ("deny", "Unverified curl/wget pipe-to-shell blocked by GenericStandards.")
    if RM_ROOT_RE.search(cmd):
        return ("deny", "Destructive 'rm -rf' on root/home path blocked by GenericStandards.")

    for segment in SEGMENT_SPLIT_RE.split(cmd):
        seg = segment.strip()
        if not seg:
            continue
        try:
            tokens = shlex.split(seg)
        except ValueError:
            tokens = seg.split()
        while tokens and (ENV_ASSIGN_RE.match(tokens[0]) or tokens[0] in {"command", "env", "sudo", "nohup"}):
            tokens.pop(0)
        if not tokens:
            continue
        exe = os.path.basename(tokens[0])
        if exe == "git":
            reason = parse_git_reason(tokens)
            if reason:
                return ("deny", reason)
    return ("allow", "")


def is_test_file(path: Path) -> bool:
    """Return True if path looks like an automated test file."""
    name = path.name
    if name in {"conftest.py", "__init__.py"}:
        return False
    in_tests = "tests" in path.parts[:-1] or "__tests__" in path.parts[:-1]
    if in_tests and (
        name.startswith("test_")
        or name.startswith("test-")
        or name.endswith("_test.py")
        or name.endswith("_test.go")
        or name.endswith(".rs")
        or ".test." in name
        or ".spec." in name
    ):
        return True
    if name.endswith("_test.go") or ".test." in name or ".spec." in name:
        return True
    return False


def is_pure_addition(tool: str, args: dict) -> bool:
    """Return True when an edit strictly preserves all matched existing lines."""
    if tool == "write_file" and args.get("Append") is True:
        return True
    if tool == "edit_file":
        if "Edits" in args and isinstance(args["Edits"], list) and args["Edits"]:
            return all(
                bool(e.get("Target")) and e["Target"] in (e.get("Replacement") or "")
                for e in args["Edits"]
                if isinstance(e, dict)
            )
        target = args.get("Target") or ""
        return bool(target) and target in (args.get("Replacement") or "")
    if tool == "Edit":
        old = args.get("old_string") or ""
        return bool(old) and old in (args.get("new_string") or "")
    if tool == "MultiEdit" and isinstance(args.get("edits"), list) and args["edits"]:
        return all(
            bool(e.get("old_string")) and e["old_string"] in (e.get("new_string") or "")
            for e in args["edits"]
            if isinstance(e, dict)
        )
    return False


def check_file_edit(tool: str, args: dict, cwd: str) -> tuple[str, str]:
    """Protect existing test files, installed gate referees, and linter configs."""
    raw_path = args.get("Path") or args.get("file_path") or ""
    if not raw_path:
        return ("allow", "")
    p = Path(raw_path)
    target = p.resolve() if p.is_absolute() else (Path(cwd) / p).resolve()

    if is_installed_referee(target) and target.name != "project-context.md":
        return (
            "deny",
            f"Modifying installed GenericStandards referee '{raw_path}' is blocked "
            "by the No-Cheat policy (fix production code instead of altering the gate).",
        )

    decision = "deny" if os.environ.get("GENERIC_STANDARDS_STRICT_TEST_DENY") == "1" else "ask"

    if target.name in GATE_CONFIG_FILES and target.is_file():
        if not (Path(cwd) / ".standards" / ".allow-config-edit").exists():
            return (
                decision,
                f"Modifying existing quality-gate configuration '{raw_path}' — "
                "GenericStandards No-Cheat policy requires fixing production code "
                "rather than weakening linter or type-checker rules without explicit "
                "user approval.",
            )

    if not is_test_file(target) or not target.is_file():
        return ("allow", "")
    if (Path(cwd) / ".standards" / ".allow-test-edit").exists():
        return ("allow", "")
    if is_pure_addition(tool, args):
        return ("allow", "")

    reason = (
        f"Modifying existing test file '{raw_path}' — GenericStandards regression policy "
        "requires fixing production code first and getting explicit user approval before "
        "changing or deleting existing tests."
    )
    return (decision, reason)


def emit_decision(harness: str, decision: str, reason: str) -> int:
    """Serialize decision in the caller harness's exact protocol."""
    if harness == "agy":
        out: dict[str, str] = {"decision": decision}
        if decision != "allow" and reason:
            out["reason"] = reason
        print(json.dumps(out))
        return 0

    if decision == "allow":
        return 0
    payload = {
        "hookSpecificOutput": {
            "hookEventName": "PreToolUse",
            "permissionDecision": decision,
            "permissionDecisionReason": reason,
        }
    }
    print(json.dumps(payload))
    if decision == "deny":
        print(reason, file=sys.stderr)
        return 2
    return 0


def main() -> int:
    """Entrypoint: read PreToolUse JSON from stdin and emit decision."""
    raw = sys.stdin.read()
    if not raw.strip():
        return 0
    try:
        data = json.loads(raw)
    except json.JSONDecodeError:
        return 0

    harness = "agy" if "toolCall" in data else "claude"
    if os.environ.get("GENERIC_STANDARDS_GUARD_OFF") == "1":
        return emit_decision(harness, "allow", "")

    if harness == "agy":
        tc = data.get("toolCall") or {}
        tool = str(tc.get("name") or "")
        args = tc.get("args") if isinstance(tc.get("args"), dict) else {}
    else:
        tool = str(data.get("tool_name") or "")
        args = data.get("tool_input") if isinstance(data.get("tool_input"), dict) else {}

    cwd = str(data.get("cwd") or os.getcwd())

    if tool in {"run_command", "Bash"}:
        cmd = str(args.get("CommandLine") or args.get("command") or "")
        decision, reason = check_shell_command(cmd)
    elif tool in {"write_file", "edit_file", "Write", "Edit", "MultiEdit"}:
        decision, reason = check_file_edit(tool, args, cwd)
    else:
        decision, reason = ("allow", "")

    return emit_decision(harness, decision, reason)


if __name__ == "__main__":
    sys.exit(main())
