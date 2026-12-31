#!/usr/bin/env python3
"""Check language-agnostic GenericStandards repository & artifact rules.

Usage: check-repo-standards.py [DIR]

Codes:
  RS101  unversioned artifact in build/ — filename must carry project version
  RS102  incomplete research/<topic>/ spike — findings.md missing or missing
         Question / Method / Results / Recommendation sections
  RS103  production code under src/ (or cmd/internal/lib) imports research/
  RS104  CHANGELOG.md missing [Unreleased]/version heading or unlinked from README.md
  RS105  dangling TODO/FIXME/HACK/XXX comment in production source
  RS106  blanket linter or type-checker suppression cheat in production source

Stdlib only; runs on Python 3.8+. Exits 0 when clean, 1 on violations.
"""

import json
import re
import sys
from pathlib import Path

REQUIRED_RESEARCH_SECTIONS = ("question", "method", "results", "recommendation")
SRC_ROOTS = ("src", "cmd", "internal", "lib", "include")
DEFERRED_SRC_ROOTS = ("src", "cmd", "internal", "lib", "pkg", "scripts", "include")
CODE_SUFFIXES = {".py", ".ts", ".tsx", ".js", ".jsx", ".mjs", ".go", ".rs", ".c", ".cc", ".cpp", ".h", ".hpp"}
DEFERRED_CODE_SUFFIXES = CODE_SUFFIXES | {".sh", ".bash"}
POLYGLOT_SKIP = {
    ".git", ".standards", ".claude", ".agent", ".agents", ".herdr", ".venv", "venv",
    "node_modules", "target", "build", "dist", "research", "tests", "docs",
    "scripts", "skills", "agents", "shared", ".skill-backups", "__pycache__",
}
SEMVER_TOKEN_RE = re.compile(r"(?:^|[-_.v])(\d+\.\d+(?:\.\d+)?)")
RESEARCH_IMPORT_RE = re.compile(
    r"(?:^\s*(?:from|import)\s+research\b|['\"](?:\.\./)+research/)",
    re.MULTILINE,
)
DEFERRED_MARKER_RE = re.compile(r"(?:#|//|/\*+)\s*(TODO|FIXME|HACK|XXX)\b")
BLANKET_SUPPRESS_PATTERNS = (
    ("file-wide Python linter/type disable", re.compile(r"#\s*(?:ruff:\s*noqa|flake8:\s*noqa|mypy:\s*ignore-errors)\b", re.IGNORECASE)),
    ("bare '# noqa' without rule code", re.compile(r"#\s*noqa\b(?!\s*:)", re.IGNORECASE)),
    ("bare '# type: ignore' without error code", re.compile(r"#\s*type:\s*ignore\b(?!\s*\[)", re.IGNORECASE)),
    ("TypeScript '@ts-ignore'/'@ts-nocheck'", re.compile(r"(?://|/\*+)\s*@ts-(?:ignore|nocheck)\b")),
    ("blanket '/* eslint-disable */'", re.compile(r"/\*+\s*eslint-disable\s*\*/")),
    ("crate/module-wide '#![allow(warnings)]'", re.compile(r"#!\[\s*allow\(\s*warnings\s*\)\s*\]")),
)
IGNORE_MARKER = "repo-std: ignore"


def _toml_section_version(text: str, sections: tuple[str, ...]) -> str | None:
    """Return `version = "..."` only from the specified TOML table section(s)."""
    in_section = False
    for raw in text.splitlines():
        ln = raw.strip()
        if not ln or ln.startswith("#"):
            continue
        if ln.startswith("["):
            header = ln.split("#", 1)[0].strip()
            in_section = header in sections
            continue
        if in_section:
            m = re.match(r'^version\s*=\s*"([^"]+)"', ln)
            if m:
                return m.group(1).strip()
    return None


def detect_declared_version(root: Path) -> str | None:
    """Read declared project version from common language manifests."""
    pkg_json = root / "package.json"
    if pkg_json.is_file():
        try:
            ver = json.loads(pkg_json.read_text(encoding="utf-8")).get("version")
            if isinstance(ver, str) and ver.strip():
                return ver.strip()
        except (OSError, json.JSONDecodeError):
            pass

    for manifest, sections in (
        ("pyproject.toml", ("[project]", "[tool.poetry]")),
        ("Cargo.toml", ("[package]",)),
    ):
        path = root / manifest
        if path.is_file():
            try:
                text = path.read_text(encoding="utf-8", errors="ignore")
            except OSError:
                continue
            ver = _toml_section_version(text, sections)
            if ver:
                return ver

    cmake = root / "CMakeLists.txt"
    if cmake.is_file():
        try:
            text = cmake.read_text(encoding="utf-8", errors="ignore")
            match = re.search(r"(?im)^\s*project\s*\([^)]*\bVERSION\s+(\d+\.\d+(?:\.\d+)?)", text)
            if match:
                return match.group(1).strip()
        except OSError:
            pass

    go_ver = root / "internal" / "version" / "version.go"
    if go_ver.is_file():
        try:
            text = go_ver.read_text(encoding="utf-8", errors="ignore")
            match = re.search(r'Version\s*=\s*"([^"]+)"', text)
            if match:
                return match.group(1).strip()
        except OSError:
            pass
    return None


def iter_source_roots(root: Path, names: tuple[str, ...]) -> list[Path]:
    """Return production source directories at root and 1-level polyglot subdirs."""
    found: list[Path] = []
    seen: set[Path] = set()

    def _add(base: Path) -> None:
        if base.is_dir() and base not in seen:
            seen.add(base)
            found.append(base)

    for folder in names:
        _add(root / folder)
    try:
        for child in sorted(root.iterdir()):
            if (
                not child.is_dir()
                or child.name.startswith(".")
                or child.name in POLYGLOT_SKIP
                or (child / ".git").exists()
            ):
                continue
            for folder in names:
                _add(child / folder)
    except OSError:
        pass
    return found


def check_build_artifacts(root: Path, violations: list[str]) -> None:
    """RS101: every file in build/ must carry a version in its filename."""
    build_dir = root / "build"
    if not build_dir.is_dir():
        return
    version = detect_declared_version(root)
    for item in sorted(build_dir.iterdir()):
        if not item.is_file() or item.name in {".gitkeep", ".gitignore"}:
            continue
        has_ver = bool(SEMVER_TOKEN_RE.search(item.name)) or bool(version and version in item.name)
        if not has_ver:
            hint = f"version '{version}'" if version else "a version token (<name>-<version>)"
            violations.append(
                f"build/{item.name}:1: RS101 unversioned artifact in build/ — "
                f"filename must include {hint}"
            )


def check_research_folders(root: Path, violations: list[str]) -> None:
    """RS102: every research/<topic>/ must contain a structured findings.md."""
    research_dir = root / "research"
    if not research_dir.is_dir():
        return
    for topic in sorted(research_dir.iterdir()):
        if not topic.is_dir() or topic.name.startswith("."):
            continue
        findings = topic / "findings.md"
        rel = f"research/{topic.name}/findings.md"
        if not findings.is_file():
            violations.append(
                f"{rel}:1: RS102 research folder missing mandatory findings.md"
            )
            continue
        try:
            text = findings.read_text(encoding="utf-8", errors="ignore")
        except OSError:
            continue
        missing = [
            sec.title()
            for sec in REQUIRED_RESEARCH_SECTIONS
            if not re.search(rf"(?im)(?:^#+\s+{sec}\b|\*\*{sec}\*\*)", text)
        ]
        if missing:
            violations.append(
                f"{rel}:1: RS102 findings.md missing required section(s): "
                + ", ".join(missing)
            )


def check_research_imports(root: Path, violations: list[str]) -> None:
    """RS103: production source directories must never import from research/."""
    for base in iter_source_roots(root, SRC_ROOTS):
        for path in sorted(base.rglob("*")):
            if not path.is_file() or path.suffix not in CODE_SUFFIXES:
                continue
            try:
                text = path.read_text(encoding="utf-8", errors="ignore")
            except OSError:
                continue
            for match in RESEARCH_IMPORT_RE.finditer(text):
                lineno = text[: match.start()].count("\n") + 1
                rel = path.relative_to(root)
                violations.append(
                    f"{rel}:{lineno}: RS103 production code imports from research/ — "
                    "promote experiments into src/ via project-update"
                )


def check_changelog(root: Path, violations: list[str]) -> None:
    """RS104: CHANGELOG.md uses Keep-a-Changelog headings and is linked from README.md."""
    changelog = root / "CHANGELOG.md"
    if not changelog.is_file():
        return
    try:
        text = changelog.read_text(encoding="utf-8", errors="ignore")
    except OSError:
        return
    if not re.search(r"(?m)^##\s+\[", text):
        violations.append(
            "CHANGELOG.md:1: RS104 CHANGELOG.md missing '## [Unreleased]' or versioned '## [x.y.z]' heading"
        )
    readme = root / "README.md"
    if (root / "docs" / "user-guide.md").is_file() and readme.is_file():
        try:
            readme_text = readme.read_text(encoding="utf-8", errors="ignore")
        except OSError:
            return
        if "CHANGELOG.md" not in readme_text:
            violations.append(
                "README.md:1: RS104 README.md should link to CHANGELOG.md"
            )


def check_deferred_work_markers(root: Path, violations: list[str]) -> None:
    """RS105: forbid dangling TODO/FIXME/HACK/XXX comments in production source."""
    for base in iter_source_roots(root, DEFERRED_SRC_ROOTS):
        for path in sorted(base.rglob("*")):
            if not path.is_file() or path.suffix not in DEFERRED_CODE_SUFFIXES:
                continue
            try:
                text = path.read_text(encoding="utf-8", errors="ignore")
            except OSError:
                continue
            rel = path.relative_to(root)
            for lineno, line in enumerate(text.splitlines(), start=1):
                if IGNORE_MARKER in line:
                    continue
                match = DEFERRED_MARKER_RE.search(line)
                if match:
                    tag = match.group(1)
                    violations.append(
                        f"{rel}:{lineno}: RS105 dangling {tag} comment in production "
                        "code — finish the permanent fix or track planned work in PLAN.md"
                    )


def check_blanket_suppressions(root: Path, violations: list[str]) -> None:
    """RS106: forbid blanket linter/type-checker suppression cheats in production code."""
    for base in iter_source_roots(root, DEFERRED_SRC_ROOTS):
        for path in sorted(base.rglob("*")):
            if not path.is_file() or path.suffix not in DEFERRED_CODE_SUFFIXES:
                continue
            try:
                text = path.read_text(encoding="utf-8", errors="ignore")
            except OSError:
                continue
            rel = path.relative_to(root)
            for lineno, line in enumerate(text.splitlines(), start=1):
                if IGNORE_MARKER in line:
                    continue
                for label, pattern in BLANKET_SUPPRESS_PATTERNS:
                    if pattern.search(line):
                        violations.append(
                            f"{rel}:{lineno}: RS106 {label} in production code — "
                            "fix the root issue or use a scoped rule code"
                        )
                        break


def main() -> int:
    """Run all repository standards checks and return exit status."""
    root = Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
    if not root.is_dir():
        print(f"check-repo-standards: not a directory: {root}", file=sys.stderr)
        return 2

    violations: list[str] = []
    check_build_artifacts(root, violations)
    check_research_folders(root, violations)
    check_research_imports(root, violations)
    check_changelog(root, violations)
    check_deferred_work_markers(root, violations)
    check_blanket_suppressions(root, violations)

    for line in violations:
        print(line)
    print(f"check-repo-standards: {len(violations)} violations")
    return 1 if violations else 0


if __name__ == "__main__":
    sys.exit(main())
