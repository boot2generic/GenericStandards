# Project Layouts & Tooling Templates

Concrete, per-language scaffolding for `project-setup`. Apply the block for the chosen
stack(s). All layouts follow the standard in `.standards/shared/project-standards.md`
(src / tests / docs / build / research) but defer to each ecosystem's idiom where it differs.

## Contents

- [Common to every stack](#common-to-every-stack)
- [Python](#python)
- [JavaScript / TypeScript](#javascript--typescript)
- [Go](#go)
- [Rust](#rust)
- [Shell / Bash](#shell--bash)
- [C / C++ (CMake)](#c--c-cmake)
- [Polyglot projects](#polyglot-projects)
- [Optional CI](#optional-ci)

> **Deterministic generator:** `project-setup` can stamp out any stack below in one command
> using `python3 .standards/shared/scaffold-project.py --stack <python-uv|typescript|go|rust|shell|cpp-cmake> --name <name>`.

---

## Common to every stack

Every project gets:

- `README.md` — one-paragraph description + quickstart (install deps, run, build).
- `CHANGELOG.md` — release history at the project root, next to the README and linked
  from it; every user-visible change adds a line (template below).
- `docs/user-guide.md` — how an end user uses the project.
- `docs/developer-guide.md` — architecture, how to develop/contribute, internals.
- `LICENSE` — the chosen license (omit if none).
- `.gitignore` — stack-appropriate; ignores generated artifacts; ignores `build/` by default.
- `build/` — built artifacts, **version in every filename** (`<name>-<version>`); created
  by the build step, not scaffolded. `research/` likewise appears on first investigation
  (`research/<topic>/findings.md` + `artifacts/`, per the shared standards).

**Every stack's `.gitignore` starts with this AI-tooling & secrets block** so no assistant
files or `.env` secrets are ever pushed (the stack-specific entries follow it):

```
# AI assistant tooling & local secrets — never pushed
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
```

**README skeleton**

```markdown
# <project name>

<one-paragraph description of what this is and who it's for>

## Quickstart

### Prerequisites
- <runtime/toolchain and version>

### Install
```sh
<install command>
```

### Run
```sh
<run command>
```

### Build  <!-- compiled languages only -->
```sh
<build command>   # output lands in ./build/<name>-<version>
```

See `docs/user-guide.md` for usage and `docs/developer-guide.md` for development.
Release history: [CHANGELOG.md](CHANGELOG.md).
```

**CHANGELOG.md skeleton** ([Keep a Changelog](https://keepachangelog.com) style, newest
first; entries move from *Unreleased* into a dated version section on release):

```markdown
# Changelog

Notable changes to this project, newest first. Categories: Added, Changed,
Fixed, Removed, Security.

## [Unreleased]
### Added
- Initial scaffold.
```

---

## Python

**Layout** (src-layout, the modern default):

```
src/<package_name>/__init__.py      # package docstring only
src/<package_name>/log_setup.py     # unified logging config (template below)
src/<package_name>/main.py          # entry point with --log-level (applications)
tests/test_placeholder.py
docs/{user-guide.md, developer-guide.md}
pyproject.toml
README.md  CHANGELOG.md  LICENSE  .gitignore
```

Python's build artifacts are already version-named: `uv build --out-dir build` drops
`<pkg>-<version>-py3-none-any.whl` and `<pkg>-<version>.tar.gz` into `build/`.

**Structure rules** (see *Python standards* in `.standards/shared/project-standards.md`):
- `__init__.py` files contain **only the package docstring** (e.g.
  `"""<package_name> package."""`) — no code, no re-exports. The docstring satisfies
  ruff's D104; anything more fails PS102.
- One class per file; as the project grows, group modules into purposeful package
  folders (`api/`, `models/`, `services/`, …), each with its own empty `__init__.py`.
- Tests are `tests/test_<module>.py` with `test_*` functions, mirroring `src/`.
- Magic values become `UPPER_SNAKE_CASE` constants; prefer stdlib symbols over bare
  literals (e.g. `http.HTTPStatus.NOT_FOUND`, not `404`).

**pyproject.toml** (uv-friendly; ruff + mypy + pytest):

```toml
[project]
name = "<package_name>"
version = "0.1.0"
requires-python = ">=3.11"
dependencies = []

[dependency-groups]
dev = ["ruff", "mypy", "pytest"]

[tool.ruff]
line-length = 100
extend-exclude = ["research", ".standards"]  # exploratory & installed gate code exempt

[tool.ruff.lint]
# PLR2004: no magic values in comparisons (backs up the shared standards checker)
# D: Google-style docstrings on every module/class/public function
# ERA: no commented-out code
select = ["E", "F", "I", "UP", "B", "PLR2004", "D", "ERA"]

[tool.ruff.lint.pydocstyle]
convention = "google"

[tool.ruff.lint.per-file-ignores]
# tests: names describe themselves (D), and asserting against literal
# expected values (PLR2004) is normal — matches the standards checker's
# own tests/ exemption.
"tests/*" = ["D", "PLR2004"]

[tool.mypy]
strict = true

[tool.pytest.ini_options]
testpaths = ["tests"]

[build-system]
requires = ["hatchling"]
build-backend = "hatchling.build"
```

**src/<package_name>/log_setup.py** — the unified logger every module uses. All output
goes through `logging` (never `print()`); modules do
`log = logging.getLogger(__name__)` at the top.

```python
"""Unified logging configuration — the single place output format is defined."""

import logging
import sys

LOG_FORMAT = "%(asctime)s %(levelname)-8s %(name)s: %(message)s"
DATE_FORMAT = "%Y-%m-%d %H:%M:%S"
RESET = "\x1b[0m"
LEVEL_COLORS = {
    "DEBUG": "\x1b[36m",  # cyan
    "INFO": "\x1b[32m",  # green
    "WARNING": "\x1b[33m",  # yellow
    "ERROR": "\x1b[31m",  # red
    "CRITICAL": "\x1b[1;31m",  # bold red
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
    """Configure the root logger once, at the entry point.

    Colors only when writing to a terminal — plain when piped/redirected.

    Args:
        level_name: Logging level name, e.g. "INFO" or "DEBUG".
    """
    level = getattr(logging, level_name.upper(), logging.INFO)
    handler = logging.StreamHandler()
    formatter_class = ColorFormatter if sys.stderr.isatty() else logging.Formatter
    handler.setFormatter(formatter_class(LOG_FORMAT, datefmt=DATE_FORMAT))
    logging.basicConfig(level=level, handlers=[handler])


def log_error(logger: logging.Logger, message: str, exc: BaseException) -> None:
    """Log an error with the standard display policy.

    The user always sees "message: {exc}"; the full stack trace is
    attached only when DEBUG is enabled.

    Args:
        logger: The module's logger.
        message: What was being attempted when it failed.
        exc: The caught exception.
    """
    logger.error("%s: %s", message, exc, exc_info=logger.isEnabledFor(logging.DEBUG))
```

**src/<package_name>/main.py** — entry-point pattern (applications): argparse exposes
`--log-level`, logging is configured once, and a top-level handler shows the user any
unexpected error before exiting non-zero.

```python
"""Application entry point."""

import argparse
import logging
import sys

from .log_setup import configure_logging, log_error

LOG_LEVELS = ["DEBUG", "INFO", "WARNING", "ERROR", "CRITICAL"]

log = logging.getLogger(__name__)


def parse_args() -> argparse.Namespace:
    """Parse command-line arguments."""
    parser = argparse.ArgumentParser(description="<what this app does>")
    parser.add_argument("--log-level", default="INFO", choices=LOG_LEVELS, help="logging verbosity")
    return parser.parse_args()


def main() -> int:
    """Run the application; return the process exit code."""
    args = parse_args()
    configure_logging(args.log_level)
    try:
        log.info("starting")
        # run the app
        return 0
    except Exception as exc:  # top level: message always, trace only at DEBUG
        log_error(log, "unhandled error", exc)
        return 1


if __name__ == "__main__":
    sys.exit(main())
```

**tests/test_placeholder.py** (annotated — mypy strict covers tests too)

```python
def test_placeholder() -> None:
    assert 1 + 1 == 2
```

**.gitignore**

```
# AI assistant tooling & local secrets — never pushed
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

__pycache__/
*.py[cod]
.pytest_cache/
.mypy_cache/
.ruff_cache/
.coverage
htmlcov/
dist/
build/
*.egg-info/
.venv/
```

**Install instructions to give the user**: `uv add --dev ruff mypy pytest`
(or `pip install ruff mypy pytest`).

---

## JavaScript / TypeScript

**Layout**:

```
src/index.ts
tests/index.test.ts
docs/{user-guide.md, developer-guide.md}
package.json  tsconfig.json  eslint.config.mjs  .prettierrc
README.md  CHANGELOG.md  LICENSE  .gitignore
```

`build/` only if it packages a distributable artifact — named `<name>-<version>` (take
the version from `package.json`); transpiled JS usually goes to `dist/` (gitignored).

**package.json** (scripts are what `detect-stack.sh` prefers — define them):

```json
{
  "name": "<project-name>",
  "version": "0.1.0",
  "type": "module",
  "scripts": {
    "lint": "eslint .",
    "format": "prettier --check .",
    "typecheck": "tsc --noEmit",
    "test": "vitest run",
    "build": "tsc -p tsconfig.build.json"
  },
  "devDependencies": {
    "@eslint/js": "^9.17.0",
    "@types/node": "^22.10.0",
    "eslint": "^9.17.0",
    "prettier": "^3.4.2",
    "typescript": "^5.7.2",
    "typescript-eslint": "^8.19.0",
    "vitest": "^2.1.8"
  }
}
```

**tsconfig.json**

```json
{
  "compilerOptions": {
    "target": "ES2022",
    "module": "ESNext",
    "moduleResolution": "Bundler",
    "strict": true,
    "noEmit": true,
    "types": ["node"]
  },
  "include": ["src", "tests"]
}
```

**tsconfig.build.json**

```json
{
  "extends": "./tsconfig.json",
  "compilerOptions": {
    "noEmit": false,
    "rootDir": "src",
    "outDir": "dist"
  },
  "include": ["src"]
}
```

**eslint.config.mjs** (ESLint v9 flat config — replaces removed `.eslintrc.json`):

```js
import js from "@eslint/js";
import tseslint from "typescript-eslint";

export default [
  { ignores: ["dist/", "build/", "coverage/", "research/", ".standards/"] },
  js.configs.recommended,
  ...tseslint.configs.recommended,
  { rules: { "no-console": "error" } },
];
```

**tests/index.test.ts**

```ts
import { test, expect } from "vitest";
test("placeholder", () => { expect(1 + 1).toBe(2); });
```

**.gitignore**

```
# AI assistant tooling & local secrets — never pushed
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

node_modules/
dist/
coverage/
.cache/
*.tsbuildinfo
build/
```

**Install instructions**: `<pm> add -D eslint prettier typescript vitest`
(use the detected package manager: pnpm/yarn/npm/bun).

---

## Go

**Layout** (Go idiom — packages at root, `cmd/` for entrypoints, `build/` for builds):

```
cmd/<app>/main.go
internal/<pkg>/<pkg>.go
internal/<pkg>/<pkg>_test.go
docs/{user-guide.md, developer-guide.md}
go.mod
.golangci.yml
README.md  CHANGELOG.md  LICENSE  .gitignore
```

Build output goes to `build/` with the version in the filename:
`go build -o build/<app>-<version> ./cmd/<app>`, where `<version>` is the app's declared
version constant (e.g. `internal/version/version.go`, also baked in via `-ldflags` if
desired).

**go.mod**: `go mod init <module-path>`

**.golangci.yml**

```yaml
version: "2"
linters:
  enable: [govet, staticcheck, errcheck]
formatters:
  enable: [gofmt]
```

**main.go** (structured stdlib `log/slog` + `--log-level`, never raw `println`):

```go
package main

import (
	"flag"
	"log/slog"
	"os"
)

func main() {
	logLevel := flag.String("log-level", "INFO", "logging verbosity (DEBUG|INFO|WARNING|ERROR)")
	flag.Parse()
	_ = logLevel // route through internal/logsetup.Configure(*logLevel)
	slog.Info("starting")
}
```

**_test.go placeholder**

```go
package <pkg>

import "testing"

func TestPlaceholder(t *testing.T) {}
```

**.gitignore**

```
# AI assistant tooling & local secrets — never pushed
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

build/
*.test
*.out
vendor/
```

**Install instructions**: `golangci-lint` is optional —
`go install github.com/golangci/golangci-lint/cmd/golangci-lint@latest`.
`go test`/`go vet`/`go fmt` are built in.

---

## Rust

**Layout** (Cargo idiom):

```
src/main.rs   (or src/lib.rs for a library)
tests/integration.rs
docs/{user-guide.md, developer-guide.md}
Cargo.toml
README.md  CHANGELOG.md  LICENSE  .gitignore
```

Cargo builds into `target/`; ship release binaries by copying them to `build/` with the
version from `Cargo.toml` in the name (`cp target/release/<app> build/<app>-<version>`).

**Cargo.toml**: `cargo init` generates it; set `[package]` name/edition and enforce Clippy
safety lints so production code returns `Result` instead of panicking on `.unwrap()`:

```toml
[lints.clippy]
unwrap_used = "deny"
dbg_macro = "deny"
```

**tests/integration.rs**

```rust
#[test]
fn placeholder() { assert_eq!(1 + 1, 2); }
```

**.gitignore**

```
# AI assistant tooling & local secrets — never pushed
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

/target
build/
Cargo.lock   # commit for binaries, ignore for libraries
```

**Install instructions**: `rustup component add clippy rustfmt`. Test runner is built in.

---

## Shell / Bash

**Layout**:

```
scripts/lib/log.sh          # TTY-colorized stderr logger (plain when piped)
scripts/<app>.sh            # set -euo pipefail, --log-level, --dry-run, --help
tests/test-<app>.sh         # smoke & regression tests
docs/{user-guide.md, developer-guide.md}
README.md  CHANGELOG.md  LICENSE  .gitignore
```

**Install instructions**: `shellcheck` is recommended (`sudo apt install shellcheck`); `bash -n` is built in.

---

## C / C++ (CMake)

**Layout**:

```
include/<pkg>/version.hpp
src/main.cpp                # --log-level + structured stderr output
tests/test_main.cpp         # registered with CTest
CMakeLists.txt              # C++20, -Wall -Wextra -Wpedantic, CTest
.clang-format
docs/{user-guide.md, developer-guide.md}
README.md  CHANGELOG.md  LICENSE  .gitignore
```

Build versioned release binaries into `build/<app>-<version>`.
**Install instructions**: `cmake`, C++20 compiler, plus optional `clang-format` / `clang-tidy`.

---

## Polyglot projects

When the user picks more than one language, give each its own subtree at the root and run
each stack's tooling independently:

```
backend/        # e.g. Go: cmd/, internal/, go.mod
frontend/       # e.g. TS: src/, package.json, tsconfig.json
docs/{user-guide.md, developer-guide.md}   # shared
README.md  LICENSE  .gitignore
```

`detect-stack.sh` already reports one block per detected stack, and the "validation
passed" rule requires all of them to pass. Put each language's `.gitignore` entries in
the root `.gitignore` (or per-subtree files).

---

## Optional CI

If the user wants CI, add a minimal GitHub Actions workflow that runs the same gate as
`project-maintain`. Keep it stack-appropriate and simple:

```yaml
# .github/workflows/ci.yml
name: ci
on: [push, pull_request]
permissions:
  contents: read
jobs:
  validate:
    runs-on: ubuntu-latest
    steps:
      # Pin third-party GitHub Actions to a full 40-char commit SHA (not a mutable tag)
      - uses: actions/checkout@<40-char-commit-sha>
      # set up the toolchain for the detected stack, then run:
      # hygiene → install → format --check → lint → type-check → test → build
```

Only add this if asked — it's not part of the default scaffold.
