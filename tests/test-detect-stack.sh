#!/usr/bin/env bash
# Tests for shared/detect-stack.sh — fixture directories per stack,
# asserting the emitted STACK blocks and key commands. No dependencies beyond bash.

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DETECT="$REPO/shared/detect-stack.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

PASS=0
FAIL=0

check() {
  # check <name> <fixture-dir> <grep-pattern>...
  local name="$1" dir="$2"; shift 2
  local out
  out="$("$DETECT" "$dir")"
  local ok=1
  for pat in "$@"; do
    if ! grep -qF "$pat" <<<"$out"; then
      echo "FAIL: $name — missing: $pat"
      echo "$out" | sed 's/^/    /'
      ok=0
    fi
  done
  if [ "$ok" = 1 ]; then echo "ok: $name"; PASS=$((PASS+1)); else FAIL=$((FAIL+1)); fi
}

fixture() { local d="$WORK/$1"; mkdir -p "$d"; echo "$d"; }

# --- python: uv beats poetry beats generic ---
d="$(fixture python-uv)"; touch "$d/uv.lock" "$d/pyproject.toml"
check "python-uv via uv.lock" "$d" "STACK=python-uv" "TEST=uv run pytest" \
  "check-python-standards.py" "BUILD=uv build --out-dir build"

d="$(fixture python-poetry)"; touch "$d/poetry.lock" "$d/pyproject.toml"
check "python-poetry via poetry.lock" "$d" "STACK=python-poetry" "INSTALL=poetry install"

d="$(fixture python-reqs)"; touch "$d/requirements.txt"
check "requirements.txt only: no build" "$d" "STACK=python-generic" \
  "INSTALL=pip install -r requirements.txt" "BUILD=unavailable"

# --- javascript: pm from lockfile, scripts win over npx fallbacks ---
d="$(fixture js-pnpm)"
cat >"$d/package.json" <<'EOF'
{ "scripts": { "lint": "eslint .", "test": "vitest run" } }
EOF
touch "$d/pnpm-lock.yaml"
check "js: pnpm + scripts preferred" "$d" "STACK=javascript" \
  "LINT=pnpm run lint" "TEST=pnpm test" "BUILD=unavailable"

d="$(fixture js-bare)"; echo '{}' >"$d/package.json"; touch "$d/tsconfig.json"
check "js: npx fallbacks + tsc via tsconfig" "$d" \
  "LINT=npx eslint ." "TYPECHECK=npx tsc --noEmit" "TEST=unavailable"

# --- go / rust ---
d="$(fixture go)"; touch "$d/go.mod"
check "go via go.mod" "$d" "STACK=go" "TEST=go test ./..."

d="$(fixture rust)"; touch "$d/Cargo.toml"
check "rust via Cargo.toml" "$d" "STACK=rust" "LINT=cargo clippy -- -D warnings"

# --- polyglot: one block per stack ---
d="$(fixture poly)"; touch "$d/go.mod"; echo '{}' >"$d/package.json"
check "polyglot emits both blocks" "$d" "STACK=go" "STACK=javascript"

# --- modern bun.lock, non-mutating FORMAT, package.json scripts isolation ---
d="$(fixture js-bun)"
cat >"$d/package.json" <<'EOF'
{
  "name": "demo",
  "dependencies": { "test": "1.0.0", "lint": "1.0.0" },
  "scripts": { "build": "bun build" }
}
EOF
touch "$d/bun.lock"
check "js: bun.lock + scripts-only lookup" "$d" "STACK=javascript" \
  "INSTALL=bun install" "BUILD=bun run build" "TEST=unavailable" "LINT=npx eslint ."

d="$(fixture py-fmt)"; touch "$d/uv.lock" "$d/pyproject.toml"
check "python-uv non-mutating FORMAT + FORMAT_FIX" "$d" \
  "FORMAT=uv run ruff format --check ." "FORMAT_FIX=uv run ruff format ."

d="$(fixture go-fmt)"; touch "$d/go.mod"
check "go non-mutating gofmt check + FORMAT_FIX" "$d" \
  'FORMAT=test -z "$(gofmt -l .)"' "FORMAT_FIX=gofmt -w ."

# --- polyglot subdirectories (backend/ + frontend/) ---
d="$(fixture poly-sub)"; mkdir -p "$d/backend" "$d/frontend"
touch "$d/backend/go.mod"
echo '{"scripts":{"test":"vitest run"}}' >"$d/frontend/package.json"
check "polyglot subdirectories emit both stacks with WORKDIR" "$d" \
  "STACK=go" "WORKDIR=backend" "(cd backend && go test ./...)" \
  "STACK=javascript" "WORKDIR=frontend" "(cd frontend && npm test)"

# --- C / C++ (CMake) ---
d="$(fixture cpp-cmake)"; printf 'cmake_minimum_required(VERSION 3.20)\nproject(demo)\n' >"$d/CMakeLists.txt"
check "cpp-cmake via CMakeLists.txt" "$d" "STACK=cpp-cmake" "ctest --test-dir .cmake-build"

# --- standalone shell scripts fallback ---
d="$(fixture shell-only)"; mkdir -p "$d/scripts"
printf '#!/usr/bin/env bash\necho ok\n' >"$d/scripts/run.sh"
check "standalone shell scripts emit STACK=shell" "$d" \
  "STACK=shell" "bash -n"

# --- fallbacks ---
d="$(fixture makefile)"; printf 'test:\n\ttrue\nbuild:\n\ttrue\n' >"$d/Makefile"
check "generic-make targets probed" "$d" "STACK=generic-make" \
  "TEST=make test" "BUILD=make build" "LINT=unavailable"

d="$(fixture empty)"
check "empty dir reports none" "$d" "STACK=none"

echo
echo "detect-stack: $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
