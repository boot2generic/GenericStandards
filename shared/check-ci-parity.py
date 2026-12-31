#!/usr/bin/env python3
"""Verify local parity with repository CI workflows (.github/workflows/*.yml).

Extracts deterministic static-analysis commands (shellcheck, python3 -m py_compile)
from GitHub Actions workflows, verifies every explicit target file exists and is
not gitignored, and executes the real linter binaries locally. Never silently
skips a CI-required tool — fails with exit 1 if the binary is unavailable or
reports any warning/error so broken pipelines are caught before git push.

Usage: check-ci-parity.py [DIR]
"""

import os
import re
import shlex
import shutil
import subprocess
import sys
from pathlib import Path

SHELLCHECK_FLAGS_WITH_ARG = {"-S", "-s", "-e", "-i", "-f", "-P", "--severity", "--shell", "--exclude", "--include", "--format", "--source-path"}


def find_shellcheck() -> list[str] | None:
    """Locate a real shellcheck binary (PATH, Nix profile, Nix store, or nix shell)."""
    sc = shutil.which("shellcheck")
    if sc:
        return [sc]
    nix_prof = Path.home() / ".nix-profile" / "bin" / "shellcheck"
    if nix_prof.is_file() and os.access(nix_prof, os.X_OK):
        return [str(nix_prof)]
    nix_store = Path("/nix/store")
    if nix_store.is_dir():
        for cand in sorted(nix_store.glob("*-shellcheck-*/bin/shellcheck")):
            if cand.is_file() and os.access(cand, os.X_OK):
                return [str(cand)]
    nix_bin = shutil.which("nix")
    if nix_bin:
        return [nix_bin, "shell", "nixpkgs#shellcheck", "-c", "shellcheck"]
    return None


def is_gitignored(root: Path, rel_path: str) -> bool:
    """Return True if git considers rel_path ignored inside root."""
    if not (root / ".git").exists():
        return False
    try:
        r = subprocess.run(
            ["git", "-c", f"safe.directory={root}", "-C", str(root), "check-ignore", "-q", "--", rel_path],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            timeout=5,
            check=False,
        )
        return r.returncode == 0
    except (OSError, subprocess.SubprocessError):
        return False


def parse_shellcheck_invocations(wf_text: str) -> list[tuple[list[str], list[str]]]:
    """Return list of (flags, target_files) for every `shellcheck` line in workflow."""
    collapsed = re.sub(r"\\\r?\n[ \t]*", " ", wf_text)
    invocations: list[tuple[list[str], list[str]]] = []
    for m in re.finditer(r"(?m)^[ \t]*(?:-[ \t]+)?(?:run:[ \t]*)?shellcheck\b([^\n]+)$", collapsed):
        raw_args = m.group(1).strip()
        if not raw_args:
            continue
        try:
            toks = shlex.split(raw_args)
        except ValueError:
            toks = raw_args.split()
        flags: list[str] = []
        files: list[str] = []
        take_arg = False
        for tok in toks:
            if tok in ("&&", "||", ";", "|"):
                break
            if take_arg:
                flags.append(tok)
                take_arg = False
                continue
            if tok in SHELLCHECK_FLAGS_WITH_ARG:
                flags.append(tok)
                take_arg = True
                continue
            if tok.startswith("-"):
                flags.append(tok)
                continue
            if not any(ch in tok for ch in ("*", "?", "[", "$")):
                files.append(tok)
        if files:
            invocations.append((flags, files))
    return invocations


def parse_py_compile_targets(wf_text: str) -> list[str]:
    """Return explicit file paths passed to `python3 -m py_compile` in workflow."""
    collapsed = re.sub(r"\\\r?\n[ \t]*", " ", wf_text)
    targets: list[str] = []
    for m in re.finditer(r"(?m)^[ \t]*(?:-[ \t]+)?(?:run:[ \t]*)?python3?\s+-m\s+py_compile\s+([^\n]+)$", collapsed):
        try:
            toks = shlex.split(m.group(1))
        except ValueError:
            toks = m.group(1).split()
        for tok in toks:
            if tok in ("&&", "||", ";", "|"):
                break
            if not tok.startswith("-") and not any(ch in tok for ch in ("*", "?", "[", "$")):
                if tok not in targets:
                    targets.append(tok)
    return targets


def main() -> int:
    root = Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
    wf_dir = root / ".github" / "workflows"
    if not wf_dir.is_dir():
        print("check-ci-parity: no CI workflows")
        return 0

    wf_files = sorted(list(wf_dir.glob("*.yml")) + list(wf_dir.glob("*.yaml")))
    if not wf_files:
        print("check-ci-parity: no CI workflows")
        return 0

    violations: list[str] = []
    checks_run = 0

    for wf in wf_files:
        try:
            text = wf.read_text(encoding="utf-8", errors="ignore")
        except OSError:
            continue
        rel_wf = wf.relative_to(root)

        for flags, files in parse_shellcheck_invocations(text):
            checks_run += 1
            missing = [f for f in files if not (root / f).is_file()]
            ignored = [f for f in files if (root / f).is_file() and is_gitignored(root, f)]
            for mf in missing:
                violations.append(f"{rel_wf}: shellcheck target missing on disk: {mf}")
            for ig in ignored:
                violations.append(f"{rel_wf}: shellcheck target is gitignored (will fail CI checkout): {ig}")
            if missing or ignored:
                continue
            sc_cmd = find_shellcheck()
            if not sc_cmd:
                violations.append(
                    f"{rel_wf}: CI requires 'shellcheck' but binary was not found locally — "
                    "install shellcheck (apt or nix profile install nixpkgs#shellcheck) before pushing"
                )
                continue
            r = subprocess.run(
                [*sc_cmd, *flags, *files],
                cwd=str(root),
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                text=True,
                timeout=60,
                check=False,
            )
            if r.returncode != 0:
                violations.append(
                    f"{rel_wf}: shellcheck {' '.join(flags)} failed (exit {r.returncode}):\n"
                    + r.stdout.strip()
                )

        py_targets = parse_py_compile_targets(text)
        if py_targets:
            checks_run += 1
            missing_py = [f for f in py_targets if not (root / f).is_file()]
            ignored_py = [f for f in py_targets if (root / f).is_file() and is_gitignored(root, f)]
            for mf in missing_py:
                violations.append(f"{rel_wf}: py_compile target missing on disk: {mf}")
            for ig in ignored_py:
                violations.append(f"{rel_wf}: py_compile target is gitignored: {ig}")
            if not missing_py and not ignored_py:
                r = subprocess.run(
                    [sys.executable, "-m", "py_compile", *py_targets],
                    cwd=str(root),
                    stdout=subprocess.PIPE,
                    stderr=subprocess.STDOUT,
                    text=True,
                    timeout=30,
                    check=False,
                )
                if r.returncode != 0:
                    violations.append(f"{rel_wf}: py_compile failed:\n{r.stdout.strip()}")

    for v in violations:
        print(v)
    print(f"check-ci-parity: {checks_run} CI check(s) verified, {len(violations)} violation(s)")
    return 1 if violations else 0


if __name__ == "__main__":
    sys.exit(main())
