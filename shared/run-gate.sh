#!/usr/bin/env bash
# run-gate.sh — deterministic, single-command validation gate for project-maintain,
# testing-agent, Antigravity (agy), and local LLMs.
#
# Runs: hygiene -> per-stack (install -> format -> lint -> type-check -> test -> build) -> cleanup.
# Optionally streams live into a visible Herdr/tmux tab or pane via live-runner.sh.
#
# Usage:
#   run-gate.sh [--fast] [--fix-format] [--skip-install] [--max-mem SIZE|auto|off] [--step-timeout SEC] [--live off|auto|tab|pane] [--name SLUG] [PROJECT_DIR]

set -euo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

FAST=0
FIX_FORMAT=0
SKIP_INSTALL=0
MAX_MEM="${RUN_GATE_MAX_MEM:-auto}"
STEP_TIMEOUT="${RUN_GATE_STEP_TIMEOUT:-600}"
LIVE_MODE="off"
LIVE_NAME="gate"
PROJECT_DIR="."

usage() {
  sed -n '2,10p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
  exit "${1:-0}"
}

while [ $# -gt 0 ]; do
  case "$1" in
    --fast)         FAST=1; shift ;;
    --fix-format)   FIX_FORMAT=1; shift ;;
    --skip-install) SKIP_INSTALL=1; shift ;;
    --max-mem)      MAX_MEM="$2"; shift 2 ;;
    --step-timeout) STEP_TIMEOUT="$2"; shift 2 ;;
    --live)         LIVE_MODE="$2"; shift 2 ;;
    --name)         LIVE_NAME="$2"; shift 2 ;;
    -h|--help)      usage 0 ;;
    -*)             echo "run-gate: unknown option: $1" >&2; exit 2 ;;
    *)              PROJECT_DIR="$1"; shift ;;
  esac
done

PROJECT_DIR="$(cd "$PROJECT_DIR" && pwd)"

# Optional live visible execution wrapper (Herdr / tmux)
if [ "$LIVE_MODE" != "off" ] && [ -z "${RUN_GATE_INSIDE_LIVE:-}" ]; then
  surface="$("$SELF_DIR/live-runner.sh" detect | awk -F= '/^SURFACE=/{print $2}')"
  if [ "$surface" != "headless" ]; then
    mode="tab"
    if [ "$LIVE_MODE" = "pane" ]; then
      mode="pane"
    fi
    fwd=("$SELF_DIR/run-gate.sh" --live off --max-mem "$MAX_MEM" --step-timeout "$STEP_TIMEOUT")
    [ "$FAST" -eq 1 ] && fwd+=(--fast)
    [ "$FIX_FORMAT" -eq 1 ] && fwd+=(--fix-format)
    [ "$SKIP_INSTALL" -eq 1 ] && fwd+=(--skip-install)
    fwd+=("$PROJECT_DIR")
    RUN_GATE_INSIDE_LIVE=1 exec "$SELF_DIR/live-runner.sh" run --name "$LIVE_NAME" --mode "$mode" --cwd "$PROJECT_DIR" -- "${fwd[@]}"
  fi
fi

cd "$PROJECT_DIR"

OVERALL_FAIL=0
FAILED_STEPS=()

report_row() {
  local step="$1" status="$2" detail="$3"
  if [ -t 1 ]; then
    local color=""
    case "$status" in
      PASS) color='\033[1;32m' ;;
      FAIL) color='\033[1;31m' ;;
      WARN|SKIP) color='\033[1;33m' ;;
      *) color='\033[0;36m' ;;
    esac
    printf "  %-12s ${color}%-6s\033[0m  %s\n" "$step" "$status" "$detail"
  else
    printf "  %-12s %-6s  %s\n" "$step" "$status" "$detail"
  fi
}

run_step() {
  local stack_label="$1" step_name="$2" cmd="$3"
  if [ "$cmd" = "unavailable" ] || [ -z "$cmd" ]; then
    report_row "$step_name" "WARN" "unavailable"
    return 0
  fi
  local out_file
  out_file="$(mktemp)"
  set +e
  if [ "$MAX_MEM" != "off" ] && [ -x "$SELF_DIR/safe-run.sh" ]; then
    "$SELF_DIR/safe-run.sh" --force --mem "$MAX_MEM" --timeout "$STEP_TIMEOUT" -- bash -c "$cmd" >"$out_file" 2>&1
  else
    bash -c "$cmd" >"$out_file" 2>&1
  fi
  local rc=$?
  set -e
  if [ "$rc" -eq 0 ]; then
    report_row "$step_name" "PASS" "$cmd"
  else
    OVERALL_FAIL=1
    FAILED_STEPS+=("${step_name}(${stack_label})")
    if [ "$rc" -eq 127 ]; then
      report_row "$step_name" "FAIL" "$cmd (command not found — install toolchain)"
    else
      report_row "$step_name" "FAIL" "$cmd (exit $rc)"
    fi
    sed 's/^/    | /' "$out_file" | head -n 60
  fi
  rm -f "$out_file"
}

cleanup_artifacts() {
  local removed=()
  local target
  for name in __pycache__ .pytest_cache .mypy_cache .ruff_cache htmlcov .cmake-build .cmake-check; do
    while IFS= read -r target; do
      [ -n "$target" ] || continue
      rm -rf "$target"
      removed+=("${target#./}")
    done < <(find . -path './.git' -prune -o -path './.venv' -prune -o -path './venv' -prune -o -path './node_modules' -prune -o -path './research' -prune -o -path './build' -prune -o -name "$name" -type d -print 2>/dev/null)
  done
  for pat in '*.pyc' '.coverage' '*.tsbuildinfo'; do
    while IFS= read -r target; do
      [ -n "$target" ] || continue
      rm -f "$target"
      removed+=("${target#./}")
    done < <(find . -path './.git' -prune -o -path './.venv' -prune -o -path './venv' -prune -o -path './node_modules' -prune -o -path './research' -prune -o -path './build' -prune -o -name "$pat" -type f -print 2>/dev/null)
  done
  if [ "${#removed[@]}" -gt 0 ]; then
    report_row "cleanup" "done" "removed ${#removed[@]} generated artifact(s)"
  else
    report_row "cleanup" "done" "clean"
  fi
}

# Step 0: Secret, PII, host-path, attribution, repo-structure & CI-workflow parity checks
printf 'Hygiene & Repo:\n'
run_step "repo" "hygiene" "python3 \"$SELF_DIR/check-hygiene.py\" ."
run_step "repo" "repo-std" "python3 \"$SELF_DIR/check-repo-standards.py\" ."
if [ -f "$SELF_DIR/check-ci-parity.py" ]; then
  run_step "repo" "ci-parity" "python3 \"$SELF_DIR/check-ci-parity.py\" ."
fi
printf '\n'

# Parse blocks from detect-stack.sh
STACK="" WORKDIR="." INSTALL="unavailable" LINT="unavailable" TYPECHECK="unavailable"
FORMAT="unavailable" FORMAT_FIX="unavailable" TEST="unavailable" BUILD="unavailable"

flush_block() {
  [ -n "$STACK" ] || return 0
  local label="$STACK"
  if [ "$WORKDIR" != "." ]; then
    label="${STACK}:${WORKDIR}"
  fi
  printf 'Stack: %s\n' "$label"

  if [ "$FAST" -eq 1 ] || [ "$SKIP_INSTALL" -eq 1 ]; then
    report_row "install" "SKIP" "(skipped)"
  else
    run_step "$label" "install" "$INSTALL"
  fi

  if [ "$FIX_FORMAT" -eq 1 ]; then
    run_step "$label" "format" "$FORMAT_FIX"
  else
    run_step "$label" "format" "$FORMAT"
  fi

  run_step "$label" "lint" "$LINT"
  run_step "$label" "type-check" "$TYPECHECK"
  run_step "$label" "test" "$TEST"

  if [ "$FAST" -eq 1 ]; then
    report_row "build" "SKIP" "(fast mode)"
  else
    run_step "$label" "build" "$BUILD"
  fi

  printf '\n'
  STACK="" WORKDIR="." INSTALL="unavailable" LINT="unavailable" TYPECHECK="unavailable"
  FORMAT="unavailable" FORMAT_FIX="unavailable" TEST="unavailable" BUILD="unavailable"
}

while IFS= read -r line || [ -n "$line" ]; do
  if [ -z "$line" ]; then
    flush_block
    continue
  fi
  key="${line%%=*}"
  val="${line#*=}"
  case "$key" in
    STACK)      STACK="$val" ;;
    WORKDIR)    WORKDIR="$val" ;;
    INSTALL)    INSTALL="$val" ;;
    LINT)       LINT="$val" ;;
    TYPECHECK)  TYPECHECK="$val" ;;
    FORMAT)     FORMAT="$val" ;;
    FORMAT_FIX) FORMAT_FIX="$val" ;;
    TEST)       TEST="$val" ;;
    BUILD)      BUILD="$val" ;;
  esac
done < <("$SELF_DIR/detect-stack.sh" "$PROJECT_DIR")
flush_block

printf 'Cleanup:\n'
cleanup_artifacts
printf '\n'

if [ "$OVERALL_FAIL" -eq 0 ]; then
  printf 'OVERALL: PASS\n'
  exit 0
else
  printf 'OVERALL: FAIL — %s\n' "${FAILED_STEPS[*]}"
  exit 1
fi
