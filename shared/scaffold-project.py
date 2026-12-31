#!/usr/bin/env python3
"""Deterministic project scaffolder for GenericStandards.

Generates 100% gate-clean boilerplate across Python (uv), TypeScript, Go, Rust,
Shell, and C++ (CMake) without forcing an LLM to hand-copy templates.

Usage:
  scaffold-project.py --stack <python-uv|typescript|go|rust|shell|cpp-cmake> \
    --name <project-name> [--type app|lib] [--license MIT|Apache-2.0|none] \
    [--dir DIR] [--force] [--dry-run]
"""

import argparse
import datetime
import json
import os
import re
import sys
from pathlib import Path

STACKS = ("python-uv", "typescript", "go", "rust", "shell", "cpp-cmake")
LICENSES = ("MIT", "Apache-2.0", "none")

AI_GITIGNORE_BLOCK = """# AI assistant tooling & local secrets — never pushed
.standards/
.claude/
CLAUDE.md
CLAUDE.local.md
.agent/
.agents/
AGENTS.md
AGENTS.local.md
GEMINI.md
.herdr/
.cursor/
.aider*
.env
.env.*
!.env.example
"""

STACK_IGNORES = {
    "python-uv": "__pycache__/\n*.py[cod]\n.pytest_cache/\n.mypy_cache/\n.ruff_cache/\n.coverage\nhtmlcov/\ndist/\nbuild/\n*.egg-info/\n.venv/\n",
    "typescript": "node_modules/\ndist/\ncoverage/\n.cache/\n*.tsbuildinfo\nbuild/\n",
    "go": "build/\n*.test\n*.out\nvendor/\n",
    "rust": "/target\nbuild/\n",
    "shell": "build/\n*.log\n",
    "cpp-cmake": ".cmake-build/\n.cmake-check/\nbuild/\n*.o\n*.a\ncompile_commands.json\n",
}

MIT_LICENSE_TEMPLATE = """MIT License

Copyright (c) {year} {owner}

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
"""

APACHE_LICENSE_HEADER = """Apache License, Version 2.0 (January 2004)
https://www.apache.org/licenses/LICENSE-2.0

Copyright {year} {owner}

Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at
    https://www.apache.org/licenses/LICENSE-2.0
Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an "AS IS" BASIS,
WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
"""


def slugify(name: str) -> tuple[str, str]:
    """Return (kebab-slug, snake_pkg) derived from project name."""
    kebab = re.sub(r"[^a-zA-Z0-9]+", "-", name.strip().lower()).strip("-") or "app"
    if kebab[0].isdigit():
        kebab = f"app-{kebab}"
    snake = kebab.replace("-", "_")
    if snake[0].isdigit():
        snake = f"pkg_{snake}"
    return kebab, snake


def common_files(stack: str, slug: str, pkg: str, lic: str) -> dict[str, str]:
    """Build stack-independent project documentation and tooling files."""
    install_map = {
        "python-uv": "uv sync",
        "typescript": "npm install",
        "go": "go mod download",
        "rust": "cargo fetch",
        "shell": "# No external runtime dependencies (Bash 5+)",
        "cpp-cmake": "# Requires cmake >= 3.20 and a C++20 compiler",
    }
    run_map = {
        "python-uv": f"uv run python -m {pkg}.main --log-level INFO",
        "typescript": "npm run build && node dist/index.js",
        "go": f"go run ./cmd/{slug} --log-level INFO",
        "rust": "cargo run -- --log-level INFO",
        "shell": f"./scripts/{slug}.sh --log-level INFO",
        "cpp-cmake": f"cmake -S . -B .cmake-build && cmake --build .cmake-build && ./.cmake-build/{slug}",
    }
    build_map = {
        "python-uv": "uv build --out-dir build",
        "typescript": "npm run build",
        "go": f"go build -o build/{slug}-0.1.0 ./cmd/{slug}",
        "rust": f"cargo build --release && cp target/release/{slug} build/{slug}-0.1.0",
        "shell": "# No compilation step",
        "cpp-cmake": f"cmake -S . -B .cmake-build && cmake --build .cmake-build && cp .cmake-build/{slug} build/{slug}-0.1.0",
    }
    readme = (
        f"# {slug}\n\n"
        f"Short description of what `{slug}` does and who it is for.\n\n"
        "## Quickstart\n\n"
        "### Install\n```sh\n"
        f"{install_map[stack]}\n```\n\n"
        "### Run\n```sh\n"
        f"{run_map[stack]}\n```\n\n"
        "### Build\n```sh\n"
        f"{build_map[stack]}   # versioned artifacts land in ./build/\n```\n\n"
        "See [docs/user-guide.md](docs/user-guide.md) for usage and "
        "[docs/developer-guide.md](docs/developer-guide.md) for architecture.\n"
        "Release history: [CHANGELOG.md](CHANGELOG.md).\n"
    )
    files = {
        "README.md": readme,
        "CHANGELOG.md": (
            "# Changelog\n\nNotable changes to this project, newest first. "
            "Categories: Added, Changed, Fixed, Removed, Security.\n\n"
            "## [Unreleased]\n### Added\n- Initial project scaffold.\n"
        ),
        "docs/user-guide.md": f"# {slug} — User Guide\n\n## Overview\n\n## Usage\n\n## Options\n",
        "docs/developer-guide.md": f"# {slug} — Developer Guide\n\n## Architecture\n\n## Testing & Quality Gate\n",
        ".gitignore": AI_GITIGNORE_BLOCK + "\n" + STACK_IGNORES[stack],
    }
    year = datetime.date.today().year
    if lic == "MIT":
        files["LICENSE"] = MIT_LICENSE_TEMPLATE.format(year=year, owner="Project Maintainers")
    elif lic == "Apache-2.0":
        files["LICENSE"] = APACHE_LICENSE_HEADER.format(year=year, owner="Project Maintainers")
    return files


def python_files(slug: str, pkg: str) -> dict[str, str]:
    """Return standards-clean Python (uv + ruff + mypy + pytest) files."""
    pyproject = (
        f'[project]\nname = "{slug}"\nversion = "0.1.0"\nrequires-python = ">=3.11"\ndependencies = []\n\n'
        '[dependency-groups]\ndev = ["ruff", "mypy", "pytest"]\n\n'
        '[tool.ruff]\nline-length = 100\nextend-exclude = ["research", ".standards"]\n\n'
        '[tool.ruff.lint]\nselect = ["E", "F", "I", "UP", "B", "PLR2004", "D", "ERA"]\n\n'
        '[tool.ruff.lint.pydocstyle]\nconvention = "google"\n\n'
        '[tool.ruff.lint.per-file-ignores]\n"tests/*" = ["D", "PLR2004"]\n\n'
        '[tool.mypy]\nstrict = true\n\n'
        '[tool.pytest.ini_options]\ntestpaths = ["tests"]\n\n'
        '[build-system]\nrequires = ["hatchling"]\nbuild-backend = "hatchling.build"\n'
    )
    log_setup = '''"""Unified logging configuration — the single place output format is defined."""

import logging
import sys

LOG_FORMAT = "%(asctime)s %(levelname)-8s %(name)s: %(message)s"
DATE_FORMAT = "%Y-%m-%d %H:%M:%S"
RESET = "\\x1b[0m"
LEVEL_COLORS = {
    "DEBUG": "\\x1b[36m",
    "INFO": "\\x1b[32m",
    "WARNING": "\\x1b[33m",
    "ERROR": "\\x1b[31m",
    "CRITICAL": "\\x1b[1;31m",
}


class ColorFormatter(logging.Formatter):
    """Colorize the level name so severity is visible at a glance."""

    def format(self, record: logging.LogRecord) -> str:
        """Format the record, coloring its level name for terminals."""
        original = record.levelname
        color = LEVEL_COLORS.get(original)
        if color:
            record.levelname = f"{color}{original}{RESET}"
        formatted = super().format(record)
        record.levelname = original
        return formatted


def configure_logging(level_name: str = "INFO") -> None:
    """Configure the root logger once at the entry point.

    Args:
        level_name: Logging level name, e.g. "INFO" or "DEBUG".
    """
    level = getattr(logging, level_name.upper(), logging.INFO)
    handler = logging.StreamHandler()
    formatter_class = ColorFormatter if sys.stderr.isatty() else logging.Formatter
    handler.setFormatter(formatter_class(LOG_FORMAT, datefmt=DATE_FORMAT))
    logging.basicConfig(level=level, handlers=[handler])


def log_error(logger: logging.Logger, message: str, exc: BaseException) -> None:
    """Log an error with stack trace shown only when DEBUG is active.

    Args:
        logger: The module's logger.
        message: What was being attempted when it failed.
        exc: The caught exception.
    """
    logger.error("%s: %s", message, exc, exc_info=logger.isEnabledFor(logging.DEBUG))
'''
    main_py = f'''"""Application entry point for {slug}."""

import argparse
import logging
import sys

from .log_setup import configure_logging, log_error

LOG_LEVELS = ["DEBUG", "INFO", "WARNING", "ERROR", "CRITICAL"]

log = logging.getLogger(__name__)


def parse_args() -> argparse.Namespace:
    """Parse command-line arguments."""
    parser = argparse.ArgumentParser(description="{slug} CLI")
    parser.add_argument("--log-level", default="INFO", choices=LOG_LEVELS, help="logging verbosity")
    return parser.parse_args()


def main() -> int:
    """Run the application; return process exit code."""
    args = parse_args()
    configure_logging(args.log_level)
    try:
        log.info("starting {slug}")
        return 0
    except Exception as exc:
        log_error(log, "unhandled error", exc)
        return 1


if __name__ == "__main__":
    sys.exit(main())
'''
    test_main = f'''import logging

from {pkg}.log_setup import ColorFormatter, configure_logging


def test_configure_logging() -> None:
    configure_logging("INFO")
    record = logging.LogRecord("demo", logging.INFO, __file__, 1, "ready", (), None)
    assert "ready" in ColorFormatter().format(record)
'''
    return {
        "pyproject.toml": pyproject,
        f"src/{pkg}/__init__.py": f'"""{pkg} package."""\n',
        f"src/{pkg}/log_setup.py": log_setup,
        f"src/{pkg}/main.py": main_py,
        "tests/__init__.py": '"""Test suite package."""\n',
        "tests/test_main.py": test_main,
    }


def typescript_files(slug: str) -> dict[str, str]:
    """Return TypeScript + ESLint v9 flat config + Vitest files."""
    pkg_json = json.dumps(
        {
            "name": slug,
            "version": "0.1.0",
            "type": "module",
            "scripts": {
                "lint": "eslint .",
                "format": "prettier --check .",
                "format:fix": "prettier --write .",
                "typecheck": "tsc --noEmit",
                "test": "vitest run",
                "build": "tsc -p tsconfig.build.json",
            },
            "devDependencies": {
                "@eslint/js": "^9.17.0",
                "@types/node": "^22.10.0",
                "eslint": "^9.17.0",
                "prettier": "^3.4.2",
                "typescript": "^5.7.2",
                "typescript-eslint": "^8.19.0",
                "vitest": "^2.1.8",
            },
        },
        indent=2,
    ) + "\n"
    tsconfig = json.dumps(
        {
            "compilerOptions": {
                "target": "ES2022",
                "module": "ESNext",
                "moduleResolution": "Bundler",
                "strict": True,
                "noEmit": True,
                "types": ["node"],
            },
            "include": ["src", "tests"],
        },
        indent=2,
    ) + "\n"
    tsconfig_build = json.dumps(
        {
            "extends": "./tsconfig.json",
            "compilerOptions": {
                "noEmit": False,
                "rootDir": "src",
                "outDir": "dist",
            },
            "include": ["src"],
        },
        indent=2,
    ) + "\n"
    eslint_cfg = '''import js from "@eslint/js";
import tseslint from "typescript-eslint";

export default [
  { ignores: ["dist/", "build/", "coverage/", "research/", ".standards/"] },
  js.configs.recommended,
  ...tseslint.configs.recommended,
  {
    rules: {
      "no-console": "error",
    },
  },
];
'''
    logger_ts = '''export type LogLevel = "DEBUG" | "INFO" | "WARNING" | "ERROR";

const LEVEL_ORDER: Record<LogLevel, number> = {
  DEBUG: 10,
  INFO: 20,
  WARNING: 30,
  ERROR: 40,
};

const LEVEL_COLORS: Record<LogLevel, string> = {
  DEBUG: "\\x1b[36m",
  INFO: "\\x1b[32m",
  WARNING: "\\x1b[33m",
  ERROR: "\\x1b[31m",
};

const RESET = "\\x1b[0m";

export function logMessage(level: LogLevel, message: string, minLevel: LogLevel = "INFO"): void {
  if (LEVEL_ORDER[level] < LEVEL_ORDER[minLevel]) {
    return;
  }
  const tag = process.stderr.isTTY ? `${LEVEL_COLORS[level]}${level}${RESET}` : level;
  process.stderr.write(`${new Date().toISOString()} ${tag} ${message}\\n`);
}
'''
    return {
        "package.json": pkg_json,
        "tsconfig.json": tsconfig,
        "tsconfig.build.json": tsconfig_build,
        "eslint.config.mjs": eslint_cfg,
        ".prettierrc": '{\n  "semi": true,\n  "singleQuote": false,\n  "printWidth": 100\n}\n',
        "src/logger.ts": logger_ts,
        "src/index.ts": f'import {{ logMessage }} from "./logger.js";\n\nexport function runApp(): number {{\n  logMessage("INFO", "starting {slug}");\n  return 0;\n}}\n',
        "tests/index.test.ts": 'import { expect, test } from "vitest";\nimport { runApp } from "../src/index.js";\n\ntest("runApp returns zero", () => {\n  expect(runApp()).toBe(0);\n});\n',
    }


def go_files(slug: str) -> dict[str, str]:
    """Return Go scaffold using stdlib log/slog and --log-level."""
    return {
        "go.mod": f"module {slug}\n\ngo 1.23\n",
        ".golangci.yml": "version: \"2\"\nlinters:\n  enable: [govet, staticcheck, errcheck]\nformatters:\n  enable: [gofmt]\n",
        "internal/version/version.go": 'package version\n\n// Version is the semantic version stamped into build/<name>-<version>.\nconst Version = "0.1.0"\n',
        "internal/version/version_test.go": 'package version\n\nimport "testing"\n\nfunc TestVersionNonEmpty(t *testing.T) {\n\tif Version == "" {\n\t\tt.Fatal("Version must not be empty")\n\t}\n}\n',
        "internal/logsetup/logger.go": '''package logsetup

import (
	"log/slog"
	"os"
	"strings"
)

// Configure initializes structured stdlib slog on stderr at the chosen level.
func Configure(levelName string) *slog.Logger {
	var level slog.Level
	switch strings.ToUpper(strings.TrimSpace(levelName)) {
	case "DEBUG":
		level = slog.LevelDebug
	case "WARNING", "WARN":
		level = slog.LevelWarn
	case "ERROR":
		level = slog.LevelError
	default:
		level = slog.LevelInfo
	}
	handler := slog.NewTextHandler(os.Stderr, &slog.HandlerOptions{Level: level})
	logger := slog.New(handler)
	slog.SetDefault(logger)
	return logger
}
''',
        f"cmd/{slug}/main.go": f'''package main

import (
	"flag"
	"os"

	"{slug}/internal/logsetup"
	"{slug}/internal/version"
)

func main() {{
	logLevel := flag.String("log-level", "INFO", "logging verbosity (DEBUG|INFO|WARNING|ERROR)")
	flag.Parse()

	logger := logsetup.Configure(*logLevel)
	logger.Info("starting", "app", "{slug}", "version", version.Version)
	os.Exit(0)
}}
''',
    }


def rust_files(slug: str, proj_type: str) -> dict[str, str]:
    """Return Rust scaffold with Clippy unwrap_used/dbg_macro guardrails."""
    cargo = (
        f'[package]\nname = "{slug}"\nversion = "0.1.0"\nedition = "2021"\n\n'
        "[lints.clippy]\nunwrap_used = \"deny\"\ndbg_macro = \"deny\"\n"
    )
    main_rs = f'''use std::error::Error;
use std::io::IsTerminal;

fn log_info(msg: &str) {{
    if std::io::stderr().is_terminal() {{
        eprintln!("\\x1b[32mINFO\\x1b[0m {slug}: {{msg}}");
    }} else {{
        eprintln!("INFO {slug}: {{msg}}");
    }}
}}

fn run() -> Result<(), Box<dyn Error>> {{
    log_info("starting");
    Ok(())
}}

fn main() {{
    if let Err(err) = run() {{
        eprintln!("ERROR: {{err}}");
        std::process::exit(1);
    }}
}}
'''
    files = {
        "Cargo.toml": cargo,
        "tests/integration.rs": "#[test]\nfn placeholder_passes() {\n    assert_eq!(1 + 1, 2);\n}\n",
    }
    if proj_type == "lib":
        files["src/lib.rs"] = "pub fn version() -> &'static str {\n    env!(\"CARGO_PKG_VERSION\")\n}\n"
    else:
        files["src/main.rs"] = main_rs
    return files


def shell_files(slug: str) -> dict[str, str]:
    """Return Bash scaffold with TTY-aware color logger and tests."""
    log_sh = '''#!/usr/bin/env bash
# Shared TTY-aware colorized logger (plain when piped).

LOG_LEVEL="${LOG_LEVEL:-INFO}"

_log_rank() {
  case "${1^^}" in
    DEBUG) echo 10 ;;
    INFO)  echo 20 ;;
    WARN|WARNING) echo 30 ;;
    ERROR) echo 40 ;;
    *)     echo 20 ;;
  esac
}

_log_emit() {
  local level="$1" color="$2"; shift 2
  [ "$(_log_rank "$level")" -ge "$(_log_rank "$LOG_LEVEL")" ] || return 0
  if [ -t 2 ]; then
    printf '%s \033[%sm%-7s\033[0m %s\n' "$(date '+%H:%M:%S')" "$color" "$level" "$*" >&2
  else
    printf '%s %-7s %s\n' "$(date '+%H:%M:%S')" "$level" "$*" >&2
  fi
}

log_debug() { _log_emit DEBUG '36' "$*"; }
log_info()  { _log_emit INFO  '32' "$*"; }
log_warn()  { _log_emit WARN  '33' "$*"; }
log_error() { _log_emit ERROR '31' "$*"; }
'''
    script_sh = f'''#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${{BASH_SOURCE[0]}}")" && pwd)"
# shellcheck source-path=SCRIPTDIR
# shellcheck source=lib/log.sh
source "$SCRIPT_DIR/lib/log.sh"

DRY_RUN=0
usage() {{
  printf 'Usage: %s [--log-level DEBUG|INFO|WARN|ERROR] [--dry-run] [--help]\\n' "$(basename "$0")"
}}

while [ $# -gt 0 ]; do
  case "$1" in
    --log-level) export LOG_LEVEL="$2"; shift 2 ;;
    --dry-run)   DRY_RUN=1; shift ;;
    -h|--help)   usage; exit 0 ;;
    *)           log_error "unknown argument: $1"; usage >&2; exit 2 ;;
  esac
done

log_info "starting {slug} (dry_run=$DRY_RUN)"
'''
    test_sh = f'''#!/usr/bin/env bash
set -euo pipefail

REPO="$(cd "$(dirname "${{BASH_SOURCE[0]}}")/.." && pwd)"
bash "$REPO/scripts/{slug}.sh" --help >/dev/null
bash "$REPO/scripts/{slug}.sh" --dry-run --log-level INFO 2>/dev/null
echo "ok: {slug}.sh cli smoke test"
'''
    return {
        "scripts/lib/log.sh": log_sh,
        f"scripts/{slug}.sh": script_sh,
        f"tests/test-{slug}.sh": test_sh,
    }


def cpp_cmake_files(slug: str, pkg: str) -> dict[str, str]:
    """Return C++20 CMake scaffold with CTest and structured logger."""
    cmake = f'''cmake_minimum_required(VERSION 3.20)
project({pkg} VERSION 0.1.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

add_executable({slug} src/main.cpp)
target_include_directories({slug} PRIVATE include)
target_compile_options({slug} PRIVATE -Wall -Wextra -Wpedantic)

include(CTest)
if(BUILD_TESTING)
  add_executable(test_main tests/test_main.cpp)
  target_include_directories(test_main PRIVATE include)
  add_test(NAME test_main COMMAND test_main)
endif()
'''
    version_hpp = f'#pragma once\n\nnamespace {pkg} {{\ninline constexpr const char* kVersion = "0.1.0";\n}}  // namespace {pkg}\n'
    main_cpp = f'''#include <iostream>
#include <string_view>
#include "{pkg}/version.hpp"

int main(int argc, char** argv) {{
  std::string_view level = "INFO";
  for (int i = 1; i + 1 < argc; ++i) {{
    if (std::string_view(argv[i]) == "--log-level") {{
      level = argv[i + 1];
    }}
  }}
  std::cerr << level << " {slug} v" << {pkg}::kVersion << "\\n";
  return 0;
}}
'''
    test_cpp = f'''#include <cassert>
#include <string_view>
#include "{pkg}/version.hpp"

int main() {{
  assert(std::string_view({pkg}::kVersion) == "0.1.0");
  return 0;
}}
'''
    return {
        "CMakeLists.txt": cmake,
        ".clang-format": "BasedOnStyle: Google\nColumnLimit: 100\n",
        f"include/{pkg}/version.hpp": version_hpp,
        "src/main.cpp": main_cpp,
        "tests/test_main.cpp": test_cpp,
    }


def collect_files(stack: str, slug: str, pkg: str, proj_type: str, lic: str) -> dict[str, str]:
    """Assemble full relative-path -> content map for the chosen stack."""
    files = common_files(stack, slug, pkg, lic)
    if stack == "python-uv":
        files.update(python_files(slug, pkg))
    elif stack == "typescript":
        files.update(typescript_files(slug))
    elif stack == "go":
        files.update(go_files(slug))
    elif stack == "rust":
        files.update(rust_files(slug, proj_type))
    elif stack == "shell":
        files.update(shell_files(slug))
    elif stack == "cpp-cmake":
        files.update(cpp_cmake_files(slug, pkg))
    return files


def parse_args() -> argparse.Namespace:
    """Parse CLI arguments."""
    parser = argparse.ArgumentParser(description="Deterministic GenericStandards project scaffolder.")
    parser.add_argument("--stack", required=True, choices=STACKS, help="project tech stack")
    parser.add_argument("--name", required=True, help="project name")
    parser.add_argument("--type", dest="proj_type", default="app", choices=("app", "lib"), help="app or lib")
    parser.add_argument("--license", dest="lic", default="MIT", choices=LICENSES, help="license type")
    parser.add_argument("--dir", dest="target_dir", default=".", help="target directory (default: .)")
    parser.add_argument("--force", action="store_true", help="overwrite existing files")
    parser.add_argument("--dry-run", action="store_true", help="preview files without writing")
    return parser.parse_args()


def main() -> int:
    """Generate project files safely and print summary."""
    args = parse_args()
    slug, pkg = slugify(args.name)
    root = Path(args.target_dir).resolve()
    files = collect_files(args.stack, slug, pkg, args.proj_type, args.lic)

    created = 0
    skipped = 0
    for rel, content in sorted(files.items()):
        dest = root / rel
        if dest.exists() and not args.force:
            print(f"  skip (exists): {rel}")
            skipped += 1
            continue
        if args.dry_run:
            print(f"  [dry-run] write: {rel}")
            created += 1
            continue
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_text(content, encoding="utf-8")
        if rel.endswith(".sh"):
            os.chmod(dest, 0o755)
        print(f"  created: {rel}")
        created += 1

    print(f"scaffold-project: stack={args.stack} name={slug} created={created} skipped={skipped}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
