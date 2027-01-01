#!/usr/bin/env python3
"""Multi-harness PreToolUse guard hook for general LLM coding agents.

Mechanically enforces four core GenericStandards rules before tool execution:
  1. Never run mutating git commands, AI attribution overrides, or destructive
     shell footguns (rm -rf /, curl|sh).
  2. Never modify or delete existing test assertions without explicit user
     approval (creating new test files or strict line-preserving appends is
     allowed).
  3. No-Cheat referee protection: never tamper with installed gate scripts,
     hook/settings configurations, or human-only bypass sentinels, and require
     explicit user approval before weakening existing linter or type-checker
     configurations.
  4. Resource & harness protection: block shell fork bombs, unbounded
     'make -j' / '--jobs' worker storms, and detached 'nohup'/'setsid'/'disown'
     background processes unless wrapped in safe-run.sh, live-runner.sh, or
     systemd-run with MemoryMax=.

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

READONLY_GIT_SUBCOMMANDS = {
    "status", "diff", "log", "show", "rev-parse", "rev-list", "ls-files",
    "ls-tree", "ls-remote", "cat-file", "describe", "shortlog", "blame",
    "grep", "check-ignore", "check-attr", "for-each-ref", "name-rev",
    "merge-base", "var", "version", "help",
}

GIT_FLAGS_WITH_ARG = {
    "-C", "-c", "--git-dir", "--work-tree", "--namespace", "--super-prefix",
    "--config-env", "--attr-source",
}

BRANCH_READONLY_FLAGS = {
    "-a", "--all", "-r", "--remotes", "-v", "-vv", "--verbose", "--list",
    "--show-current", "--contains", "--no-contains", "--merged", "--no-merged",
    "--points-at", "--format", "--sort", "--color", "--no-color", "--column",
    "--no-column", "--abbrev", "--no-abbrev", "-l",
}
BRANCH_FLAGS_WITH_ARG = {
    "--contains", "--no-contains", "--merged", "--no-merged", "--points-at",
    "--format", "--sort", "--color", "--column", "--abbrev",
}

TAG_READONLY_FLAGS = {"-l", "--list", "-v", "--verify", "--contains", "--no-contains", "--points-at", "-n"}
CONFIG_READONLY_FLAGS = {"--get", "--get-all", "--get-regexp", "--list", "-l", "--show-origin", "--show-scope"}
CONFIG_MUTATE_FLAGS = {"--unset", "--unset-all", "--add", "--replace-all", "--remove-section", "--rename-section", "-e", "--edit"}

ATTR_OVERRIDE_RE = re.compile(
    r"\b(?:GIT_AUTHOR_NAME|GIT_AUTHOR_EMAIL|GIT_COMMITTER_NAME|GIT_COMMITTER_EMAIL)="
    r"|--author="
    r"|Co-Authored-By:\s*[^\n]*(?:Claude|Anthropic|Copilot|Cursor|Codex|Gemini|Antigravity|GPT|AI Assistant|LLM)",  # hygiene: ignore
    re.IGNORECASE,
)

CURL_PIPE_SH_RE = re.compile(
    r"\b(?:curl|wget)\b[^|\n]*\|\s*(?:sudo\s+(?:-[A-Za-z]+\s+)*)?(?:/[\w./-]+/)?(?:env\s+)?(?:ba|z|da|k|fi)?sh\b",
    re.IGNORECASE,
)

FORK_BOMB_RE = re.compile(
    r"(?:^|[;&|()\s])([A-Za-z0-9_:.-]+)\s*\(\s*\)\s*\{\s*\1\s*\|\s*\1\s*&"
)

MAKE_SHORT_J_RE = re.compile(r"^-[ksBnqrRStwdeipv]*j(\d*)$")

ENV_ASSIGN_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=")

TOOL_EDIT_NAMES = {
    "write_file", "edit_file", "Write", "Edit", "MultiEdit", "NotebookEdit",
    "write_to_file", "replace_file_content", "multi_replace_file_content",
    "edit_notebook",
}

GATE_CONFIG_FILES = {
    "ruff.toml", ".ruff.toml", "mypy.ini", ".mypy.ini", ".flake8",
    ".golangci.yml", ".golangci.yaml", "tsconfig.json", "tsconfig.build.json",
    "eslint.config.js", "eslint.config.mjs", "eslint.config.ts",
    ".eslintrc", ".eslintrc.json", ".eslintrc.js", ".eslintrc.cjs",
    ".eslintrc.yml", "biome.json",
}

MANIFEST_GATE_SECTION_RE = re.compile(
    r"\[(?:tool\.(?:ruff|mypy|pytest|flake8|pyright)|lints)\b"
)

SKIP_CHEAT_RE = re.compile(
    r"(?:@pytest\.mark\.(?:skip|skipif|xfail)|@unittest\.skip|pytest\.(?:skip|xfail)\()"
)
TEST_DEF_RE = re.compile(r"(?m)^\s*(?:async\s+)?def\s+(test_[A-Za-z0-9_]+)\s*\(")

PROTECTED_HOOK_DIRS = {".agents", ".claude", ".standards", "generic-standards"}
PROTECTED_HOOK_FILES = {"hooks.json", "settings.json", "settings.local.json"}
HUMAN_ONLY_SENTINELS = {".allow-test-edit", ".allow-config-edit"}

SHELL_CONTROL_TOKENS = {";", "&", "&&", "|", "||", "(", ")", "{", "}", "\n"}
SHELL_REDIR_TOKENS = {">", ">>", "1>", "1>>", "&>", "&>>", ">|"}

WRAPPER_NOARG = {"command", "nohup"}
WRAPPER_OPTS_WITH_ARG: dict[str, set[str]] = {
    "env": {"-u", "--unset", "-C", "--chdir", "-S", "--split-string"},
    "sudo": {"-u", "-g", "-C", "-h", "-p", "-r", "-t", "-T", "-U"},
    "nice": {"-n", "--adjustment"},
    "stdbuf": {"-i", "-o", "-e"},
    "timeout": {"-k", "-s", "--kill-after", "--signal"},
}


def is_installed_referee(target: Path) -> bool:
    """Return True if path targets an installed project/user GenericStandards referee."""
    if target.name == "project-context.md":
        return False
    parts = target.parts
    for i in range(len(parts) - 1):
        pair = parts[i:i + 2]
        if pair in {(".standards", "shared"), (".claude", "shared"), ("plugins", "generic-standards")}:
            return True
    for i in range(len(parts) - 2):
        if parts[i:i + 3] == ("share", "generic-standards", "shared"):
            return True
    xdg = os.environ.get("XDG_DATA_HOME", "").strip()
    if xdg:
        try:
            ref_dir = (Path(xdg) / "generic-standards" / "shared").resolve()
            if ref_dir == target or ref_dir in target.parents:
                return True
        except OSError:
            pass
    return False


def is_protected_system_file(target: Path) -> str | None:
    """Return a deny reason if target is a referee, sentinel, or hook config."""
    if target.name in HUMAN_ONLY_SENTINELS:
        return (
            f"Creating or modifying human-only sentinel '{target.name}' is blocked "
            "by GenericStandards (only the user may create approval sentinels)."
        )
    if target.name in PROTECTED_HOOK_FILES and target.parent.name in PROTECTED_HOOK_DIRS:
        return (
            f"Modifying harness hook/settings config '{target}' is blocked "
            "by GenericStandards No-Cheat policy."
        )
    if is_installed_referee(target):
        return (
            f"Modifying installed GenericStandards referee '{target}' is blocked "
            "by the No-Cheat policy (fix production code instead of altering the gate)."
        )
    return None


def _is_rm_root_command(tokens: list[str]) -> bool:
    if not tokens or os.path.basename(tokens[0]) != "rm":
        return False
    recursive = False
    force = False
    targets: list[str] = []
    after_dd = False
    for tok in tokens[1:]:
        if not after_dd and tok == "--":
            after_dd = True
            continue
        if not after_dd and tok.startswith("--"):
            if tok == "--recursive":
                recursive = True
            elif tok == "--force":
                force = True
            continue
        if not after_dd and tok.startswith("-") and len(tok) > 1:
            if "r" in tok or "R" in tok:
                recursive = True
            if "f" in tok:
                force = True
            continue
        targets.append(tok)
    if not (recursive and force):
        return False
    for t in targets:
        cleaned = t.rstrip("/") or "/"
        if cleaned in {"/", "/*", "~", "$HOME", "${HOME}"}:
            return True
    return False


def parse_git_reason(tokens: list[str]) -> str | None:
    """Inspect a git argv list using a strict read-only subcommand allowlist."""
    idx = 1
    while idx < len(tokens):
        tok = tokens[idx]
        if tok in {"--version", "--help", "-h"}:
            return None
        if tok in GIT_FLAGS_WITH_ARG:
            idx += 2
            continue
        if tok.startswith("-"):
            idx += 1
            continue

        sub = tok
        rest = tokens[idx + 1:]
        if sub in READONLY_GIT_SUBCOMMANDS:
            return None
        if sub == "symbolic-ref":
            non_flags = [r for r in rest if not r.startswith("-")]
            if len(non_flags) <= 1 and not any(f in {"-d", "--delete"} for f in rest):
                return None
            return "Mutating 'git symbolic-ref' blocked by GenericStandards."
        if sub == "branch":
            i = 0
            while i < len(rest):
                a = rest[i]
                if a in BRANCH_FLAGS_WITH_ARG:
                    i += 2
                    continue
                if any(a.startswith(f + "=") for f in BRANCH_FLAGS_WITH_ARG):
                    i += 1
                    continue
                if a in BRANCH_READONLY_FLAGS:
                    i += 1
                    continue
                return "Mutating 'git branch' operation blocked by GenericStandards."
            return None
        if sub == "tag":
            if not rest or any(f in TAG_READONLY_FLAGS for f in rest):
                if not any(f in {"-a", "-s", "-u", "-d", "-f", "--delete", "--force", "--sign", "--annotate"} for f in rest):
                    return None
            return "Mutating 'git tag' operation blocked by GenericStandards."
        if sub == "remote":
            if not rest or rest[0] in {"-v", "--verbose", "show", "get-url"}:
                return None
            return f"Mutating 'git remote {rest[0]}' blocked by GenericStandards."
        if sub == "submodule":
            if not rest or rest[0] == "status":
                return None
            return f"Mutating 'git submodule {rest[0]}' blocked by GenericStandards."
        if sub == "stash":
            if rest and rest[0] in {"list", "show"}:
                return None
            return "Mutating 'git stash' blocked by GenericStandards."
        if sub == "worktree":
            if rest and rest[0] == "list":
                return None
            return "Mutating 'git worktree' blocked by GenericStandards."
        if sub == "config":
            if any(f in CONFIG_MUTATE_FLAGS for f in rest):
                return "Mutating 'git config' blocked by GenericStandards."
            if any(f in CONFIG_READONLY_FLAGS for f in rest):
                return None
            return "Mutating 'git config' write blocked by GenericStandards."
        return f"Mutating git command 'git {sub}' blocked by GenericStandards (git belongs to the user)."
    return None


def _strip_wrappers(tokens: list[str]) -> list[str]:
    """Strip leading env assignments and wrapper commands (env/sudo/nohup/timeout/nice/stdbuf)."""
    out = list(tokens)
    while out:
        head = out[0]
        if ENV_ASSIGN_RE.match(head):
            out.pop(0)
            continue
        base = os.path.basename(head)
        if base in WRAPPER_NOARG:
            out.pop(0)
            while out and out[0].startswith("-") and out[0] != "--":
                out.pop(0)
            if out and out[0] == "--":
                out.pop(0)
            continue
        if base in WRAPPER_OPTS_WITH_ARG:
            opts_with_arg = WRAPPER_OPTS_WITH_ARG[base]
            out.pop(0)
            while out and out[0].startswith("-") and out[0] != "--":
                opt = out.pop(0)
                if opt in opts_with_arg and out:
                    out.pop(0)
            if out and out[0] == "--":
                out.pop(0)
            if base == "timeout" and out and not out[0].startswith("-"):
                out.pop(0)  # duration argument
            while base == "env" and out and ENV_ASSIGN_RE.match(out[0]):
                out.pop(0)
            continue
        break
    return out


def _extract_cmd_substitutions(cmd: str) -> list[str]:
    """Extract unquoted $(...) and `...` command substitution bodies."""
    subs: list[str] = []
    i = 0
    n = len(cmd)
    in_sq = False
    while i < n:
        ch = cmd[i]
        if ch == "'" and (i == 0 or cmd[i - 1] != "\\"):
            in_sq = not in_sq
            i += 1
            continue
        if not in_sq and ch == "$" and i + 1 < n and cmd[i + 1] == "(":
            depth = 1
            j = i + 2
            while j < n and depth > 0:
                if cmd[j] == "(":
                    depth += 1
                elif cmd[j] == ")":
                    depth -= 1
                j += 1
            if depth == 0:
                subs.append(cmd[i + 2:j - 1])
                i = j
                continue
        if not in_sq and ch == "`":
            j = cmd.find("`", i + 1)
            if j > i:
                subs.append(cmd[i + 1:j])
                i = j + 1
                continue
        i += 1
    return subs


def _tokenize_segments(cmd: str) -> list[list[str]]:
    """Split shell command into unquoted pipeline/list segments using shlex."""
    lexer = shlex.shlex(cmd, posix=True, punctuation_chars=";&|()")
    lexer.whitespace_split = True
    try:
        raw_tokens = list(lexer)
    except ValueError:
        raw_tokens = cmd.split()

    segments: list[list[str]] = []
    cur: list[str] = []
    for tok in raw_tokens:
        if tok in SHELL_CONTROL_TOKENS or tok == ";;":
            if cur:
                segments.append(cur)
                cur = []
        else:
            cur.append(tok)
    if cur:
        segments.append(cur)
    return segments


def _resolve_target(raw_path: str, cwd: str) -> Path | None:
    cleaned = raw_path.strip()
    if not cleaned or cleaned.startswith("-"):
        return None
    expanded = os.path.expanduser(cleaned)
    p = Path(expanded)
    try:
        return p.resolve() if p.is_absolute() else (Path(cwd) / p).resolve()
    except OSError:
        return p


def _check_shell_target_path(raw_path: str, cwd: str, is_existing_check: bool = True) -> tuple[str, str] | None:
    target = _resolve_target(raw_path, cwd)
    if target is None:
        return None
    deny_reason = is_protected_system_file(target)
    if deny_reason:
        return ("deny", deny_reason)
    decision = "deny" if os.environ.get("GENERIC_STANDARDS_STRICT_TEST_DENY") == "1" else "ask"
    if target.name in GATE_CONFIG_FILES and (not is_existing_check or target.is_file()):
        if not (Path(cwd) / ".standards" / ".allow-config-edit").exists():
            return (
                decision,
                f"Modifying existing quality-gate configuration '{raw_path}' via shell — "
                "GenericStandards No-Cheat policy requires fixing production code first.",
            )
    if is_test_file(target) and (not is_existing_check or target.is_file()):
        if not (Path(cwd) / ".standards" / ".allow-test-edit").exists():
            return (
                decision,
                f"Modifying existing test file '{raw_path}' via shell — "
                "GenericStandards regression policy requires user approval before altering tests.",
            )
    return None


def _check_segment_file_mutations(tokens: list[str], cwd: str) -> tuple[str, str] | None:
    """Detect shell redirections and file-mutating commands targeting protected files."""
    # 1. Output redirections (> file, >> file, >file)
    for idx, tok in enumerate(tokens):
        if tok in SHELL_REDIR_TOKENS and idx + 1 < len(tokens):
            hit = _check_shell_target_path(tokens[idx + 1], cwd)
            if hit:
                return hit
        elif tok.startswith((">>", ">", "1>", "1>>", "&>")) and len(tok) > 1:
            rhs = tok.lstrip("012&>")
            if rhs:
                hit = _check_shell_target_path(rhs, cwd)
                if hit:
                    return hit

    clean = _strip_wrappers([t for t in tokens if t not in SHELL_REDIR_TOKENS])
    if not clean:
        return None
    exe = os.path.basename(clean[0])
    args = clean[1:]

    # 2. Inline python/perl/node mutation strings naming protected sentinels/referees
    if exe.startswith(("python", "perl", "ruby", "node")):
        joined = " ".join(args)
        for sentinel in HUMAN_ONLY_SENTINELS:
            if sentinel in joined:
                return ("deny", f"Shell scripting reference to human-only sentinel '{sentinel}' blocked.")
        if any(marker in joined for marker in (".standards/shared/", "generic-standards/shared/", ".agents/hooks.json", ".claude/settings.json")):
            if any(op in joined for op in ("write_text", "write_bytes", "open(", "unlink", "remove", "replace", "rename", "chmod")):
                return ("deny", "Shell scripting mutation of installed GenericStandards referee/hook blocked.")

    # 3. In-place sed/perl
    if exe in {"sed", "perl"}:
        in_place = any(a == "-i" or a.startswith("-i") or a == "--in-place" or a.startswith("--in-place=") for a in args)
        if in_place:
            for a in args:
                if not a.startswith("-"):
                    hit = _check_shell_target_path(a, cwd)
                    if hit:
                        return hit

    # 4. Direct file mutation tools
    if exe in {"rm", "truncate", "tee", "chmod", "chattr", "touch"}:
        for a in args:
            if not a.startswith("-"):
                hit = _check_shell_target_path(a, cwd)
                if hit:
                    return hit
    elif exe in {"cp", "mv"}:
        non_flags = [a for a in args if not a.startswith("-")]
        if non_flags:
            hit = _check_shell_target_path(non_flags[-1], cwd)
            if hit:
                return hit
            if exe == "mv":
                for src in non_flags[:-1]:
                    hit = _check_shell_target_path(src, cwd)
                    if hit:
                        return hit
    elif exe == "dd":
        for a in args:
            if a.startswith("of="):
                hit = _check_shell_target_path(a[3:], cwd)
                if hit:
                    return hit
    return None


def _skip_env_and_command(tokens: list[str]) -> list[str]:
    """Strip leading env assignments and command/env/sudo wrappers without stripping nohup/setsid."""
    out = list(tokens)
    while out:
        head = out[0]
        if head in SHELL_REDIR_TOKENS:
            out.pop(0)
            if out:
                out.pop(0)
            continue
        if ENV_ASSIGN_RE.match(head):
            out.pop(0)
            continue
        base = os.path.basename(head)
        if base == "command":
            out.pop(0)
            while out and out[0].startswith("-") and out[0] != "--":
                out.pop(0)
            if out and out[0] == "--":
                out.pop(0)
            continue
        if base in {"env", "sudo", "nice", "stdbuf"}:
            opts_with_arg = WRAPPER_OPTS_WITH_ARG[base]
            out.pop(0)
            while out and out[0].startswith("-") and out[0] != "--":
                opt = out.pop(0)
                if opt in opts_with_arg and out:
                    out.pop(0)
            if out and out[0] == "--":
                out.pop(0)
            while base == "env" and out and ENV_ASSIGN_RE.match(out[0]):
                out.pop(0)
            continue
        break
    return out


def _segment_unbounded_detach_reason(seg_tokens: list[str]) -> str | None:
    """Block disown and unbounded nohup/setsid background jobs unless resource-bounded."""
    rest = _skip_env_and_command(seg_tokens)
    if not rest:
        return None
    base = os.path.basename(rest[0])
    if base == "disown":
        return (
            "Detached 'disown' background process blocked by GenericStandards "
            "(orphaned jobs can exhaust host RAM/swap and freeze Claude/Antigravity; "
            "run bounded tasks via safe-run.sh or live-runner.sh)."
        )
    if base not in {"nohup", "setsid"}:
        return None

    inner = rest[1:]
    while inner and inner[0].startswith("-") and inner[0] != "--":
        inner.pop(0)
    if inner and inner[0] == "--":
        inner.pop(0)
    inner = _skip_env_and_command(inner)
    if inner:
        inner_exe = os.path.basename(inner[0])
        if inner_exe in {"safe-run.sh", "live-runner.sh"}:
            return None
        if inner_exe == "systemd-run" and any("MemoryMax=" in tok for tok in inner[1:]):
            return None
    return (
        f"Unbounded detached background command ('{base}') blocked by GenericStandards — "
        "wrap heavy or long-running scripts in '.standards/shared/safe-run.sh --mem <SIZE> "
        "--timeout <SEC> -- <cmd>' or 'live-runner.sh' so they cannot orphan or exhaust host RAM/swap."
    )


def _has_unbounded_make_jobs(tokens: list[str]) -> bool:
    """Return True if make/gmake invokes -j or --jobs without a positive integer limit."""
    if not tokens or os.path.basename(tokens[0]) not in {"make", "gmake"}:
        return False
    args = tokens[1:]
    for idx, tok in enumerate(args):
        if tok == "--":
            break
        if tok in {"-j", "--jobs"}:
            nxt = args[idx + 1] if idx + 1 < len(args) else ""
            if not nxt.isdigit() or int(nxt) < 1:
                return True
            continue
        if tok.startswith("--jobs="):
            val = tok.split("=", 1)[1]
            if not val.isdigit() or int(val) < 1:
                return True
            continue
        m = MAKE_SHORT_J_RE.match(tok)
        if m:
            digits = m.group(1)
            if digits:
                if int(digits) < 1:
                    return True
            else:
                nxt = args[idx + 1] if idx + 1 < len(args) else ""
                if not nxt.isdigit() or int(nxt) < 1:
                    return True
    return False


def check_shell_command(cmd: str, cwd: str = ".", _depth: int = 0) -> tuple[str, str]:
    """Return (decision, reason) for a shell command string."""
    if _depth > 4:
        return ("allow", "")
    if ATTR_OVERRIDE_RE.search(cmd):
        return ("deny", "AI git attribution / author override blocked by GenericStandards.")
    if CURL_PIPE_SH_RE.search(cmd):
        return ("deny", "Unverified curl/wget pipe-to-shell blocked by GenericStandards.")
    if FORK_BOMB_RE.search(cmd):
        return ("deny", "Shell fork-bomb pattern blocked by GenericStandards.")

    # Inspect unquoted command substitutions $(...) and `...`
    for sub in _extract_cmd_substitutions(cmd):
        dec, reason = check_shell_command(sub, cwd, _depth + 1)
        if dec != "allow":
            return (dec, reason)

    pending_ask: tuple[str, str] | None = None

    for seg in _tokenize_segments(cmd):
        detach_reason = _segment_unbounded_detach_reason(seg)
        if detach_reason:
            return ("deny", detach_reason)

        mut = _check_segment_file_mutations(seg, cwd)
        if mut:
            if mut[0] == "deny":
                return mut
            pending_ask = pending_ask or mut

        tokens = _strip_wrappers(seg)
        if not tokens:
            continue
        if _is_rm_root_command(tokens):
            return ("deny", "Destructive 'rm -rf' on root/home path blocked by GenericStandards.")
        if _has_unbounded_make_jobs(tokens):
            return (
                "deny",
                "Unbounded 'make -j' / '--jobs' (infinite parallel jobs) blocked by "
                "GenericStandards — specify an explicit bounded worker count such as "
                "'make -j4' to prevent host RAM/swap exhaustion.",
            )

        exe = os.path.basename(tokens[0])
        if exe == "git":
            reason = parse_git_reason(tokens)
            if reason:
                return ("deny", reason)
        elif exe in {"sh", "bash", "zsh", "dash", "ksh"}:
            for idx, tok in enumerate(tokens[1:], start=1):
                if tok in {"-c", "-lc", "-ec", "-euoc"} and idx + 1 < len(tokens):
                    dec, reason = check_shell_command(tokens[idx + 1], cwd, _depth + 1)
                    if dec == "deny":
                        return (dec, reason)
                    if dec != "allow":
                        pending_ask = pending_ask or (dec, reason)

    if pending_ask:
        return pending_ask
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
        or name.endswith(".bats")
        or ".test." in name
        or ".spec." in name
    ):
        return True
    if name.endswith("_test.go") or ".test." in name or ".spec." in name:
        return True
    return False


def _pair_is_pure_append(old: str, new: str) -> bool:
    """Return True only if all lines in `old` are preserved verbatim at the start of `new`."""
    if not isinstance(old, str) or not isinstance(new, str) or not old or not new:
        return False
    t_lines = old.splitlines()
    r_lines = new.splitlines()
    if not t_lines or len(r_lines) < len(t_lines):
        return False
    if r_lines[:len(t_lines)] != t_lines:
        return False
    added = "\n".join(r_lines[len(t_lines):])
    if SKIP_CHEAT_RE.search(added):
        return False
    old_defs = set(TEST_DEF_RE.findall(old))
    new_defs = set(TEST_DEF_RE.findall(added))
    if old_defs & new_defs:
        return False
    return True


def is_pure_addition(tool: str, args: dict, target: Path) -> bool:
    """Return True when an edit strictly preserves all matched existing lines."""
    if tool == "write_file" and args.get("Append") is True:
        content = args.get("Content") or ""
        if not isinstance(content, str) or SKIP_CHEAT_RE.search(content):
            return False
        try:
            existing = target.read_text(encoding="utf-8", errors="ignore")
        except OSError:
            return False
        if set(TEST_DEF_RE.findall(existing)) & set(TEST_DEF_RE.findall(content)):
            return False
        return True
    if tool == "edit_file":
        if "Edits" in args:
            edits = args.get("Edits")
            if not isinstance(edits, list) or not edits:
                return False
            return all(
                isinstance(e, dict) and _pair_is_pure_append(e.get("Target"), e.get("Replacement"))
                for e in edits
            )
        return _pair_is_pure_append(args.get("Target"), args.get("Replacement"))
    if tool == "Edit":
        return _pair_is_pure_append(args.get("old_string"), args.get("new_string"))
    if tool == "MultiEdit":
        edits = args.get("edits")
        if not isinstance(edits, list) or not edits:
            return False
        return all(
            isinstance(e, dict) and _pair_is_pure_append(e.get("old_string"), e.get("new_string"))
            for e in edits
        )
    if tool == "replace_file_content":
        return _pair_is_pure_append(args.get("TargetContent"), args.get("ReplacementContent"))
    if tool == "multi_replace_file_content":
        chunks = args.get("ReplacementChunks")
        if not isinstance(chunks, list) or not chunks:
            return False
        return all(
            isinstance(c, dict) and _pair_is_pure_append(c.get("TargetContent"), c.get("ReplacementContent"))
            for c in chunks
        )
    return False


def _collect_edit_text(args: dict) -> str:
    """Collect text strings from file-edit tool args to inspect manifest sections."""
    pieces: list[str] = []
    for key in ("Content", "CodeContent", "Target", "Replacement", "old_string", "new_string", "TargetContent", "ReplacementContent"):
        val = args.get(key)
        if isinstance(val, str):
            pieces.append(val)
    for list_key in ("Edits", "edits", "ReplacementChunks"):
        items = args.get(list_key)
        if isinstance(items, list):
            for it in items:
                if isinstance(it, dict):
                    for sub_v in it.values():
                        if isinstance(sub_v, str):
                            pieces.append(sub_v)
    return "\n".join(pieces)


def check_file_edit(tool: str, args: dict, cwd: str) -> tuple[str, str]:
    """Protect existing test files, installed gate referees, sentinels, and linter configs."""
    raw_path = (
        args.get("Path")
        or args.get("file_path")
        or args.get("TargetFile")
        or args.get("notebook_path")
        or ""
    )
    if not raw_path:
        return ("allow", "")
    target = _resolve_target(str(raw_path), cwd)
    if target is None:
        return ("allow", "")

    deny_reason = is_protected_system_file(target)
    if deny_reason:
        return ("deny", deny_reason)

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

    if target.name in {"pyproject.toml", "Cargo.toml"} and target.is_file():
        if MANIFEST_GATE_SECTION_RE.search(_collect_edit_text(args)):
            if not (Path(cwd) / ".standards" / ".allow-config-edit").exists():
                return (
                    decision,
                    f"Modifying linter/type-checker section inside '{raw_path}' — "
                    "GenericStandards No-Cheat policy requires fixing production code "
                    "rather than weakening quality-gate rules without explicit approval.",
                )

    if not is_test_file(target) or not target.is_file():
        return ("allow", "")
    if (Path(cwd) / ".standards" / ".allow-test-edit").exists():
        return ("allow", "")
    if is_pure_addition(tool, args, target):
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
        decision, reason = check_shell_command(cmd, cwd)
    elif tool in TOOL_EDIT_NAMES:
        decision, reason = check_file_edit(tool, args, cwd)
    else:
        decision, reason = ("allow", "")

    return emit_decision(harness, decision, reason)


if __name__ == "__main__":
    sys.exit(main())
