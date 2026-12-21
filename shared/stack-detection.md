# Stack Detection & Canonical Commands

This is the human-reviewable source of truth for how the `project-*` skills detect a
project's tech stack and what commands they run for each lifecycle step. The
deterministic implementation lives in `detect-stack.sh` (same directory) — this doc
explains the rules and lets you review/adjust the defaults. **If you change a default
here, update `detect-stack.sh` to match.**

## How detection works

1. Detect by **marker file presence**.
2. Resolve ties by **most-specific-wins** (a lockfile beats a bare manifest).
3. **Report every detected stack.** Polyglot repos (e.g. a Go service with a JS
   frontend) get one command block per stack, and "validation passed" requires all of
   them to pass.
4. When no standard tool applies to a step, report `unavailable` — **never invent a
   command**. Callers skip that step and warn rather than failing.

Run it with `./.standards/shared/detect-stack.sh [DIR]` (or `shared/detect-stack.sh` in the suite repo).

## Command table

| Stack id | Markers (priority order) | Install | Lint | Type-check | Format (check / fix) | Test | Build |
|---|---|---|---|---|---|---|---|
| `python-uv` | `uv.lock` | `uv sync` | `uv run ruff check .` + standards⁶ | `uv run mypy .` | `uv run ruff format --check .` / `uv run ruff format .` | `uv run pytest` | `uv build --out-dir build` |
| `python-poetry` | `poetry.lock` | `poetry install` | `poetry run ruff check .` + standards⁶ | `poetry run mypy .` | `poetry run ruff format --check .` / `poetry run ruff format .` | `poetry run pytest` | `poetry build --output build` |
| `python-generic` | `pyproject.toml` / `setup.py` / `requirements.txt` | `pip install -e .` (or `-r requirements.txt`) | `ruff check .` + standards⁶ | `mypy .` | `ruff format --check .` / `ruff format .` | `pytest` | `python -m build --outdir build`¹ |
| `javascript` | `package.json` (+ lockfile → pm) | `<pm> install` | `<pm> run lint` / `npx eslint .` | `<pm> run typecheck` / `npx tsc --noEmit`² | `<pm> run format:check` / `npx prettier --check .` (fix: `--write`) | `<pm> test`³ | `<pm> run build`³ |
| `go` | `go.mod` | `go mod download` | `golangci-lint run` / `go vet ./...`⁴ | — (via build) | `test -z "$(gofmt -l .)"` / `gofmt -w .` | `go test ./...` | `go build ./...` |
| `rust` | `Cargo.toml` | `cargo fetch` | `cargo clippy -- -D warnings` | — (via build) | `cargo fmt --check` / `cargo fmt` | `cargo test` | `cargo build` |
| `cpp-cmake` | `CMakeLists.txt` | — | `clang-tidy` / `cmake -S . -B .cmake-check` | — (via build) | `clang-format --dry-run --Werror` / `-i` | `cmake --build` + `ctest` | `cmake --build .cmake-build` |
| `generic-make` | `Makefile` (no known stack) | — | `make lint`⁵ | — | `make format`/`make fmt`⁵ | `make test`⁵ | `make build` / `make` |
| `shell` | `*.sh` (no known stack/Makefile) | — | `bash -n` (+ `shellcheck` if installed) | — | — | `tests/test*.sh` (if present) | — |
| `none` | nothing recognized | — | — | — | — | — | — |

**Notes**
1. `python-generic` build is `unavailable` when only `requirements.txt` is present (no packaging metadata).
2. JS type-check falls back to `tsc --noEmit` only when `tsconfig.json` exists; otherwise `unavailable`.
3. JS package-manager resolution: `pnpm-lock.yaml` → pnpm, `yarn.lock` → yarn, `bun.lockb` or `bun.lock` → bun, `package-lock.json` (or none) → npm. **Scripts defined inside `"scripts"` in `package.json` always win** over the `npx` fallbacks; a step is `unavailable` if neither a script nor a fallback applies.
   Polyglot subdirectories (1-level child dirs like `backend/` + `frontend/`) are also scanned automatically; each block emits `WORKDIR=<relpath|.>` and wraps subdirectory commands cleanly.
4. Go lint uses `golangci-lint run` when that binary is on PATH, else `go vet ./...`.
5. `generic-make` steps are `unavailable` unless the corresponding Makefile target exists.
6. Every Python lint step also runs `check-python-standards.py` (same shared directory,
   stdlib-only) — it enforces the *Python standards* in `project-standards.md` that ruff
   doesn't cover: one class per file (PS101), empty `__init__.py` (PS102), test
   placement/naming in `tests/test_*.py` (PS103), magic values as named constants
   (PS104), `http.HTTPStatus` over bare status codes (PS105), no unlabeled literals in
   function bodies (PS106), repeated literals promoted to constants (PS107), no
   swallowed exceptions — every handler logs the error or re-raises (PS108), no
   `print()` — output goes through the unified logger (PS109), and stack traces gated
   to DEBUG — no `logger.exception()` or bare `exc_info=True` (PS110). Message text
   (`raise`/logger/argparse arguments) is exempt from the literal rules, and PS104–PS109
   are skipped under `tests/` — and `research/` is excluded entirely (exploratory code
   is gate-exempt by standard). The scaffold's ruff config additionally enables
   `PLR2004` as a backstop.
7. Build artifacts land in `build/` with the version in every filename
   (`<name>-<version>`, per the Artifact hygiene standard). Python build tools emit
   versioned files natively; for Go/Rust the gate's BUILD command is a compile check,
   and the versioned copy into `build/` is the release step documented in the layouts
   reference.

## Adjusting the defaults

To add a stack or change a tool, edit both the row above and the matching block in
`detect-stack.sh`. Keep the output contract stable (the `KEY=value` block shape), since
all the project-* skills parse it.
