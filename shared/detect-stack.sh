#!/usr/bin/env bash
# detect-stack.sh — detect the project's tech stack(s) and emit the canonical
# command set for each. Language-agnostic. Used by all project-* skills so that
# stack resolution is identical everywhere (no per-skill prose drift).
#
# Usage:   ./detect-stack.sh [PROJECT_DIR]
#          PROJECT_DIR defaults to the current directory.
#
# Output:  one block per detected stack, blank-line separated. Each block:
#            STACK=<id>
#            WORKDIR=<relpath|.>
#            INSTALL=<cmd|unavailable>
#            LINT=<cmd|unavailable>
#            TYPECHECK=<cmd|unavailable>
#            FORMAT=<cmd|unavailable>        (non-mutating check mode)
#            FORMAT_FIX=<cmd|unavailable>    (write mode)
#            TEST=<cmd|unavailable>
#            BUILD=<cmd|unavailable>
#          Scans the project root and immediate 1-level subdirectories (for
#          polyglot layouts like backend/ + frontend/). If no known stack is
#          found, probes a Makefile (generic-make), then standalone shell
#          scripts (shell), or emits STACK=none if nothing matches.

set -euo pipefail

# Resolve our own directory before cd so helper scripts shipped alongside this
# script are referenced by absolute path.
SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PY_STANDARDS="python3 \"$SELF_DIR/check-python-standards.py\" ."

DIR="${1:-.}"
cd "$DIR"

wrap_cmd() {
  local workdir="$1" cmd="$2"
  if [ "$cmd" = "unavailable" ] || [ "$workdir" = "." ]; then
    printf '%s' "$cmd"
  else
    local qdir
    printf -v qdir '%q' "$workdir"
    printf '(cd %s && %s)' "$qdir" "$cmd"
  fi
}

emit() {
  # emit STACK WORKDIR INSTALL LINT TYPECHECK FORMAT FORMAT_FIX TEST BUILD
  local stack="$1" workdir="$2"
  printf 'STACK=%s\n'      "$stack"
  printf 'WORKDIR=%s\n'    "$workdir"
  printf 'INSTALL=%s\n'    "$(wrap_cmd "$workdir" "$3")"
  printf 'LINT=%s\n'       "$(wrap_cmd "$workdir" "$4")"
  printf 'TYPECHECK=%s\n'  "$(wrap_cmd "$workdir" "$5")"
  printf 'FORMAT=%s\n'     "$(wrap_cmd "$workdir" "$6")"
  printf 'FORMAT_FIX=%s\n' "$(wrap_cmd "$workdir" "$7")"
  printf 'TEST=%s\n'       "$(wrap_cmd "$workdir" "$8")"
  printf 'BUILD=%s\n'      "$(wrap_cmd "$workdir" "$9")"
  printf '\n'
}

has_pkg_script() {
  local pkg_json="$1" key="$2"
  if command -v python3 >/dev/null 2>&1; then
    python3 - "$pkg_json" "$key" <<'PY' 2>/dev/null
import json, sys
try:
    with open(sys.argv[1], encoding="utf-8") as fh:
        data = json.load(fh)
    scripts = data.get("scripts")
    sys.exit(0 if isinstance(scripts, dict) and sys.argv[2] in scripts else 1)
except Exception:
    sys.exit(1)
PY
    return $?
  fi
  # Pure-awk fallback: only match inside the "scripts": { ... } block
  awk -v k="$key" '
    /"scripts"[[:space:]]*:[[:space:]]*\{/ { in_s = 1 }
    in_s && $0 ~ ("\"" k "\"[[:space:]]*:") { found = 1; exit 0 }
    in_s && /\}/ { in_s = 0 }
    END { exit (found ? 0 : 1) }
  ' "$pkg_json" 2>/dev/null
}

pkg_script_is_check_mode() {
  local pkg_json="$1" key="$2"
  if command -v python3 >/dev/null 2>&1; then
    python3 - "$pkg_json" "$key" <<'PY' 2>/dev/null
import json, re, sys
try:
    with open(sys.argv[1], encoding="utf-8") as fh:
        data = json.load(fh)
    val = (data.get("scripts") or {}).get(sys.argv[2], "")
    ok = isinstance(val, str) and bool(re.search(r"(?:--check\b|-c\b|--list-different\b|check\b)", val))
    sys.exit(0 if ok else 1)
except Exception:
    sys.exit(1)
PY
    return $?
  fi
  return 1
}

FOUND=0

scan_dir() {
  local d="$1"

  # ---------- Python ----------
  # Precedence: uv.lock > poetry.lock > generic (pyproject/setup.py/requirements).
  if [ -f "$d/uv.lock" ]; then
    FOUND=1
    emit "python-uv" "$d" \
      "uv sync" \
      "uv run ruff check . && $PY_STANDARDS" \
      "uv run mypy ." \
      "uv run ruff format --check ." \
      "uv run ruff format ." \
      "uv run pytest" \
      "uv build --out-dir build"
  elif [ -f "$d/poetry.lock" ]; then
    FOUND=1
    emit "python-poetry" "$d" \
      "poetry install" \
      "poetry run ruff check . && $PY_STANDARDS" \
      "poetry run mypy ." \
      "poetry run ruff format --check ." \
      "poetry run ruff format ." \
      "poetry run pytest" \
      "poetry build --output build"
  elif [ -f "$d/pyproject.toml" ] || [ -f "$d/setup.py" ] || [ -f "$d/requirements.txt" ]; then
    FOUND=1
    local py_install py_build
    if [ -f "$d/requirements.txt" ] && [ ! -f "$d/pyproject.toml" ] && [ ! -f "$d/setup.py" ]; then
      py_install="pip install -r requirements.txt"
      py_build="unavailable"
    else
      py_install="pip install -e ."
      py_build="python -m build --outdir build"
    fi
    emit "python-generic" "$d" \
      "$py_install" \
      "ruff check . && $PY_STANDARDS" \
      "mypy ." \
      "ruff format --check ." \
      "ruff format ." \
      "pytest" \
      "$py_build"
  fi

  # ---------- JavaScript / TypeScript ----------
  if [ -f "$d/package.json" ]; then
    FOUND=1
    local pm js_install js_lint js_typecheck js_format js_format_fix js_test js_build
    if   [ -f "$d/pnpm-lock.yaml" ];                    then pm="pnpm"
    elif [ -f "$d/yarn.lock" ];                         then pm="yarn"
    elif [ -f "$d/bun.lockb" ] || [ -f "$d/bun.lock" ]; then pm="bun"
    elif [ -f "$d/package-lock.json" ];                 then pm="npm"
    else pm="npm"; fi

    js_install="$pm install"
    if has_pkg_script "$d/package.json" lint; then js_lint="$pm run lint"; else js_lint="npx eslint ."; fi
    if has_pkg_script "$d/package.json" typecheck; then js_typecheck="$pm run typecheck"
    elif [ -f "$d/tsconfig.json" ]; then js_typecheck="npx tsc --noEmit"
    else js_typecheck="unavailable"; fi

    if has_pkg_script "$d/package.json" "format:check"; then js_format="$pm run format:check"
    elif has_pkg_script "$d/package.json" format && pkg_script_is_check_mode "$d/package.json" format; then js_format="$pm run format"
    else js_format="npx prettier --check ."; fi

    if has_pkg_script "$d/package.json" "format:fix"; then js_format_fix="$pm run format:fix"
    elif has_pkg_script "$d/package.json" "format:write"; then js_format_fix="$pm run format:write"
    else js_format_fix="npx prettier --write ."; fi

    if has_pkg_script "$d/package.json" test;  then js_test="$pm test"; else js_test="unavailable"; fi
    if has_pkg_script "$d/package.json" build; then js_build="$pm run build"; else js_build="unavailable"; fi

    emit "javascript" "$d" \
      "$js_install" "$js_lint" "$js_typecheck" "$js_format" "$js_format_fix" "$js_test" "$js_build"
  fi

  # ---------- Go ----------
  if [ -f "$d/go.mod" ]; then
    FOUND=1
    local go_lint
    if command -v golangci-lint >/dev/null 2>&1; then go_lint="golangci-lint run"; else go_lint="go vet ./..."; fi
    emit "go" "$d" \
      "go mod download" \
      "$go_lint" \
      "unavailable" \
      'test -z "$(gofmt -l .)"' \
      "gofmt -w ." \
      "go test ./..." \
      "go build ./..."
  fi

  # ---------- Rust ----------
  if [ -f "$d/Cargo.toml" ]; then
    FOUND=1
    emit "rust" "$d" \
      "cargo fetch" \
      "cargo clippy -- -D warnings" \
      "unavailable" \
      "cargo fmt --check" \
      "cargo fmt" \
      "cargo test" \
      "cargo build"
  fi

  # ---------- C / C++ (CMake) ----------
  if [ -f "$d/CMakeLists.txt" ]; then
    FOUND=1
    local cpp_lint cpp_fmt cpp_fmt_fix
    if command -v clang-tidy >/dev/null 2>&1 && [ -f "$d/compile_commands.json" ]; then
      cpp_lint='find src -maxdepth 3 -type f \( -name "*.c" -o -name "*.cc" -o -name "*.cpp" \) -exec clang-tidy -p . {} +'
    else
      cpp_lint="cmake -S . -B .cmake-check"
    fi
    if command -v clang-format >/dev/null 2>&1; then
      cpp_fmt='find src include -type f \( -name "*.c" -o -name "*.cpp" -o -name "*.h" -o -name "*.hpp" \) 2>/dev/null | xargs -r clang-format --dry-run --Werror'
      cpp_fmt_fix='find src include -type f \( -name "*.c" -o -name "*.cpp" -o -name "*.h" -o -name "*.hpp" \) 2>/dev/null | xargs -r clang-format -i'
    else
      cpp_fmt="unavailable"
      cpp_fmt_fix="unavailable"
    fi
    emit "cpp-cmake" "$d" \
      "unavailable" \
      "$cpp_lint" \
      "unavailable" \
      "$cpp_fmt" \
      "$cpp_fmt_fix" \
      "cmake -S . -B .cmake-build -DBUILD_TESTING=ON && cmake --build .cmake-build && ctest --test-dir .cmake-build --output-on-failure" \
      "cmake -S . -B .cmake-build && cmake --build .cmake-build"
  fi
}

# 1. Scan project root
scan_dir "."

# 2. Scan immediate 1-level subdirectories for polyglot repos (e.g. backend/ + frontend/)
for sub in */; do
  [ -d "$sub" ] || continue
  sub="${sub%/}"
  case "$sub" in
    .git|.standards|.claude|.agent|.agents|.herdr|.venv|venv|node_modules|target|build|dist|research|tests|docs|scripts|skills|agents|shared|.skill-backups|__pycache__)
      continue
      ;;
  esac
  scan_dir "$sub"
done

# 3. Generic fallbacks (Makefile, then standalone shell scripts)
if [ "$FOUND" -eq 0 ]; then
  if [ -f Makefile ] || [ -f makefile ]; then
    has_target() { grep -qE "^$1[[:space:]]*:" Makefile makefile 2>/dev/null; }
    if has_target lint;   then M_LINT="make lint";   else M_LINT="unavailable"; fi
    if has_target format; then M_FORMAT="make format"; M_FORMAT_FIX="make format"
    elif has_target fmt;  then M_FORMAT="make fmt"; M_FORMAT_FIX="make fmt"
    else M_FORMAT="unavailable"; M_FORMAT_FIX="unavailable"; fi
    if has_target test;   then M_TEST="make test";   else M_TEST="unavailable"; fi
    if has_target build;  then M_BUILD="make build"
    elif has_target all;  then M_BUILD="make all"
    else M_BUILD="unavailable"; fi
    emit "generic-make" "." \
      "unavailable" "$M_LINT" "unavailable" "$M_FORMAT" "$M_FORMAT_FIX" "$M_TEST" "$M_BUILD"
  elif find . -maxdepth 3 -type f -name '*.sh' -not -path './.git/*' -not -path './.standards/*' -not -path './.claude/*' -not -path './research/*' | grep -q .; then
    SH_LINT='find . -maxdepth 3 -type f -name "*.sh" -not -path "./.git/*" -not -path "./.standards/*" -not -path "./.claude/*" -not -path "./research/*" -exec bash -n {} +'
    if command -v shellcheck >/dev/null 2>&1; then
      SH_LINT="$SH_LINT && find . -maxdepth 3 -type f -name \"*.sh\" -not -path \"./.git/*\" -not -path \"./.standards/*\" -not -path \"./.claude/*\" -not -path \"./research/*\" -exec shellcheck -x -P SCRIPTDIR {} +"
    fi
    if find ./tests -maxdepth 2 -type f -name 'test*.sh' 2>/dev/null | grep -q .; then
      SH_TEST='find tests -maxdepth 2 -type f -name "test*.sh" | sort | while IFS= read -r t; do bash "$t" || exit 1; done'
    else
      SH_TEST="unavailable"
    fi
    emit "shell" "." \
      "unavailable" "$SH_LINT" "unavailable" "unavailable" "unavailable" "$SH_TEST" "unavailable"
  else
    emit "none" "." "unavailable" "unavailable" "unavailable" "unavailable" "unavailable" "unavailable" "unavailable"
  fi
fi
