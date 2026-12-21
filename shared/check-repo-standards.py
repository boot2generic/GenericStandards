#!/usr/bin/env python3
"""Check language-agnostic GenericStandards repository & artifact rules.

Usage: check-repo-standards.py [DIR]

Codes:
  RS101  unversioned artifact in build/ — filename must carry project version
  RS102  incomplete research/<topic>/ spike — findings.md missing or missing
         Question / Method / Results / Recommendation sections
  RS103  production code under src/ (or cmd/internal/lib) imports research/
  RS104  CHANGELOG.md missing [Unreleased]/version heading or unlinked from README.md

Stdlib only; runs on Python 3.8+. Exits 0 when clean, 1 on violations.
"""

import json
import re
import sys
from pathlib import Path

REQUIRED_RESEARCH_SECTIONS = ("question", "method", "results", "recommendation")
SRC_ROOTS = ("src", "cmd", "internal", "lib")
CODE_SUFFIXES = {".py", ".ts", ".tsx", ".js", ".jsx", ".mjs", ".go", ".rs"}
SEMVER_TOKEN_RE = re.compile(r"(?:^|[-_.v])(\d+\.\d+(?:\.\d+)?)")
RESEARCH_IMPORT_RE = re.compile(
    r"(?:^\s*(?:from|import)\s+research\b|['\"](?:\.\./)+research/)",
    re.MULTILINE,
)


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

    for manifest in ("pyproject.toml", "Cargo.toml"):
        path = root / manifest
        if path.is_file():
            try:
                text = path.read_text(encoding="utf-8", errors="ignore")
            except OSError:
                continue
            match = re.search(r'(?m)^\s*version\s*=\s*"([^"]+)"', text)
            if match:
                return match.group(1).strip()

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


def check_build_artifacts(root: Path, violations: list[str]) -> None:
    """RS101: every file in build/ must carry a version in its filename."""
    build_dir = root / "build"
    if not build_dir.is_dir():
        return
    version = detect_declared_version(root)
    for item in sorted(build_dir.iterdir()):
        if not item.is_file() or item.name in {".gitkeep", ".gitignore"}:
            continue
        if version:
            has_ver = version in item.name
        else:
            has_ver = bool(SEMVER_TOKEN_RE.search(item.name))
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
    for folder in SRC_ROOTS:
        base = root / folder
        if not base.is_dir():
            continue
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

    for line in violations:
        print(line)
    print(f"check-repo-standards: {len(violations)} violations")
    return 1 if violations else 0


if __name__ == "__main__":
    sys.exit(main())
