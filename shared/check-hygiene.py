#!/usr/bin/env python3
"""Check repository hygiene: secrets, personal host paths, AI attribution, and .env safety.

Usage: check-hygiene.py [DIR]

Codes:
  HG101  secret or private key material detected in tracked/source files
  HG102  hardcoded personal home path (/home/<user>/ or /Users/<user>/)
  HG103  AI assistant git/PR attribution string detected
  HG104  .env file present without a matching .gitignore rule

Inline suppression: add `# hygiene: ignore` (or `<!-- hygiene: ignore -->`)
on a line for intentional test fixtures or documentation examples.

Stdlib only; runs on Python 3.8+. Exits 0 when clean, 1 on violations.
"""

import fnmatch
import os
import re
import subprocess
import sys
from pathlib import Path

SKIP_DIRS = {
    ".git", ".venv", "venv", "__pycache__", ".mypy_cache", ".ruff_cache",
    ".pytest_cache", "node_modules", "build", "dist", ".eggs", ".tox",
    ".skill-backups", "target",
}

AI_TOOLING_DIRS = {".standards", ".claude", ".agent", ".agents", ".herdr"}
AI_RULE_FILES = {"AGENTS.md", "GEMINI.md", "CLAUDE.md", "CLAUDE.local.md"}
MAX_FILE_BYTES = 2 * 1024 * 1024
BINARY_SNIFF_BYTES = 4096

PLACEHOLDER_USERS = {
    "user", "username", "alice", "bob", "example", "runner",
    "ubuntu", "debian", "root", "test", "app", "dev", "ci",
}

IGNORE_MARKERS = ("hygiene: ignore", "hygiene:ignore")

SECRET_PATTERNS = [
    ("private key block", re.compile(r"-----BEGIN (?:RSA |OPENSSH |EC |DSA |PGP )?PRIVATE KEY-----")),
    ("AWS access key ID", re.compile(r"\bAKIA[0-9A-Z]{16}\b")),
    ("GitHub token", re.compile(r"\b(?:ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{36,}\b")),
    ("GitHub fine-grained PAT", re.compile(r"\bgithub_pat_[A-Za-z0-9_]{40,}\b")),
    ("API secret key", re.compile(r"\bsk-(?:ant|proj)-[A-Za-z0-9_-]{20,}\b")),
    ("Slack token", re.compile(r"\bxox[baprs]-[A-Za-z0-9-]{20,}\b")),
    ("Google API key", re.compile(r"\bAIza[0-9A-Za-z_-]{35}\b")),
]

HOME_PATH_RE = re.compile(r"(?<![A-Za-z0-9_])(?:/home/|/Users/)([A-Za-z0-9_.-]+)/")

AI_ATTR_RE = re.compile(
    r"Co-Authored-By:\s*[^\n]*(?:Claude|Anthropic|Copilot|Cursor|Codex|Gemini|Antigravity|GPT|AI Assistant|LLM|noreply@anthropic\.com)"  # hygiene: ignore
    r"|Generated (?:with|by)\s+\[?(?:Claude Code|Antigravity|GitHub Copilot|Cursor|AI Assistant|LLM)",  # hygiene: ignore
    re.IGNORECASE,
)

NEGATION_RE = re.compile(
    r"\b(?:never|no|not|without|forbidden|suppress|strip|trailer|credit line|rule|prohibit)\b",
    re.IGNORECASE,
)


def is_binary(path: Path) -> bool:
    try:
        with path.open("rb") as fh:
            chunk = fh.read(BINARY_SNIFF_BYTES)
        return b"\x00" in chunk
    except OSError:
        return True


def in_ai_tooling(rel: Path) -> bool:
    return any(part in AI_TOOLING_DIRS for part in rel.parts[:-1]) or rel.name in AI_RULE_FILES


def in_tests(rel: Path) -> bool:
    return "tests" in rel.parts[:-1]


ENV_SAFE_TEMPLATES = {".env.example", ".env.sample", ".env.template"}


def _is_git_repo(root: Path) -> bool:
    return (root / ".git").exists()


def _gitignore_matches(name: str, gitignore: Path) -> bool:
    """Evaluate root .gitignore patterns sequentially (honoring ! negations)."""
    if not gitignore.is_file():
        return False
    try:
        lines = gitignore.read_text(encoding="utf-8", errors="ignore").splitlines()
    except OSError:
        return False
    ignored = False
    for raw in lines:
        ln = raw.strip()
        if not ln or ln.startswith("#"):
            continue
        neg = ln.startswith("!")
        pat = ln[1:] if neg else ln
        pat = pat.lstrip("/")
        if not pat or pat.endswith("/"):
            continue
        if fnmatch.fnmatch(name, pat):
            ignored = not neg
    return ignored


def check_dotenv(root: Path, violations: list[str]) -> set[str]:
    """Check all .env and .env.* files in root; return set of safely ignored names."""
    safely_ignored: set[str] = set()
    try:
        entries = sorted(root.iterdir())
    except OSError:
        return safely_ignored

    in_git = _is_git_repo(root)
    gitignore = root / ".gitignore"

    for item in entries:
        if not item.is_file():
            continue
        name = item.name
        if name != ".env" and not name.startswith(".env."):
            continue
        if name in ENV_SAFE_TEMPLATES:
            continue

        is_ignored = False
        if in_git:
            try:
                tracked = subprocess.run(
                    ["git", "-c", f"safe.directory={root}", "-C", str(root),
                     "ls-files", "--error-unmatch", "--", name],
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                    timeout=5,
                    check=False,
                ).returncode == 0
                ign = subprocess.run(
                    ["git", "-c", f"safe.directory={root}", "-C", str(root),
                     "check-ignore", "-q", "--", name],
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                    timeout=5,
                    check=False,
                ).returncode == 0
                is_ignored = ign and not tracked
            except (OSError, subprocess.SubprocessError):
                is_ignored = _gitignore_matches(name, gitignore)
        else:
            is_ignored = _gitignore_matches(name, gitignore)

        if is_ignored:
            safely_ignored.add(name)
        else:
            violations.append(
                f"{name}:1: HG104 {name} file present without a matching .gitignore entry"
            )
    return safely_ignored


def iter_candidate_files(root: Path, ignored_env: set[str]):
    """Yield (abs_path, rel_path) honoring .gitignore when inside a git repo."""
    if _is_git_repo(root):
        try:
            proc = subprocess.run(
                ["git", "-c", f"safe.directory={root}", "-C", str(root),
                 "ls-files", "-z", "--cached", "--others", "--exclude-standard"],
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
                timeout=15,
                check=False,
            )
            if proc.returncode == 0:
                entries = [
                    s.decode("utf-8", errors="surrogateescape")
                    for s in proc.stdout.split(b"\x00")
                    if s
                ]
                for rel_s in sorted(entries):
                    rel = Path(rel_s)
                    if any(part in SKIP_DIRS for part in rel.parts):
                        continue
                    path = root / rel
                    if path.is_symlink() or not path.is_file():
                        continue
                    yield path, rel
                return
        except (OSError, subprocess.SubprocessError):
            pass

    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = sorted(d for d in dirnames if d not in SKIP_DIRS)
        cur = Path(dirpath)
        for fname in sorted(filenames):
            path = cur / fname
            if path.is_symlink() or not path.is_file():
                continue
            rel = path.relative_to(root)
            if len(rel.parts) == 1 and rel.name in ignored_env:
                continue
            yield path, rel


def check_file(path: Path, rel: Path, violations: list[str]) -> bool:
    try:
        size = path.stat().st_size
    except OSError:
        return False
    if size > MAX_FILE_BYTES or is_binary(path):
        return False

    try:
        text = path.read_text(encoding="utf-8", errors="ignore")
    except OSError:
        return False

    skip_path_and_attr = in_ai_tooling(rel)
    skip_attr_tests = in_tests(rel)

    for lineno, line in enumerate(text.splitlines(), start=1):
        if any(marker in line for marker in IGNORE_MARKERS):
            continue

        for label, pattern in SECRET_PATTERNS:
            if pattern.search(line):
                violations.append(
                    f"{rel}:{lineno}: HG101 {label} detected — remove secrets from source"
                )

        if not skip_path_and_attr:
            for match in HOME_PATH_RE.finditer(line):
                username = match.group(1).lower()
                if username not in PLACEHOLDER_USERS:
                    violations.append(
                        f"{rel}:{lineno}: HG102 hardcoded personal home path "
                        f"'{match.group(0)}' — use $HOME / Path.home()"
                    )

        if not skip_path_and_attr and not skip_attr_tests:
            if AI_ATTR_RE.search(line) and not NEGATION_RE.search(line):
                violations.append(
                    f"{rel}:{lineno}: HG103 AI assistant attribution detected — "
                    "only human contributors may be credited"
                )

    return True


def main() -> int:
    root = Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
    if not root.is_dir():
        print(f"check-hygiene: not a directory: {root}", file=sys.stderr)
        return 2

    violations: list[str] = []
    checked = 0
    ignored_env = check_dotenv(root, violations)

    for path, rel in iter_candidate_files(root, ignored_env):
        if check_file(path, rel, violations):
            checked += 1

    for line in violations:
        print(line)
    print(f"check-hygiene: {checked} files checked, {len(violations)} violations")
    return 1 if violations else 0


if __name__ == "__main__":
    sys.exit(main())
