#!/usr/bin/env bash
# Tests for shared/live-runner.sh (headless + isolated ephemeral tmux server)
# and shared/run-gate.sh (end-to-end validation gate + cleanup).

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LIVE="$REPO/shared/live-runner.sh"
GATE="$REPO/shared/run-gate.sh"
WORK="$(mktemp -d)"
TMUX_SOCK="gs-test-$$"

cleanup() {
  tmux -L "$TMUX_SOCK" kill-server >/dev/null 2>&1 || true
  rm -rf "$WORK"
}
trap cleanup EXIT

PASS=0
FAIL=0

ok()   { echo "ok: $1"; PASS=$((PASS+1)); }
fail() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

# --- 1. live-runner.sh headless surface (exit 0 + non-zero propagation) ---
out="$("$LIVE" run --surface headless --name unit -- echo "hello-headless")"
rc=$?
if [ "$rc" -eq 0 ] && grep -qF "hello-headless" <<<"$out"; then
  ok "live-runner headless: exit 0 and captured output"
else
  fail "live-runner headless: rc=$rc out=$out"
fi

set +e
out="$("$LIVE" run --surface headless --name failtest -- bash -c 'echo boom-err; exit 7')"
rc=$?
set -e
if [ "$rc" -eq 7 ] && grep -qF "boom-err" <<<"$out"; then
  ok "live-runner headless: propagates exact non-zero exit code (7)"
else
  fail "live-runner headless non-zero: rc=$rc (expected 7)"
fi

# --- 2. live-runner.sh isolated tmux server (real PTY, tab reuse, pane mode, close) ---
if command -v tmux >/dev/null 2>&1; then
  tmux -L "$TMUX_SOCK" new-session -d -s test-sess -n main "sleep 60"

  det="$("$LIVE" detect --tmux-socket "$TMUX_SOCK")"
  if grep -qF "SURFACE=tmux" <<<"$det" && grep -qF "session=test-sess" <<<"$det"; then
    ok "live-runner detect: finds isolated tmux session"
  else
    fail "live-runner detect failed: $det"
  fi

  # Tab mode: verify real PTY ([ -t 1 ]) and screen capture
  out="$("$LIVE" run --tmux-socket "$TMUX_SOCK" --name verify --mode tab -- bash -c 'test -t 1 && echo PTY_IS_REAL_1')"
  rc=$?
  if [ "$rc" -eq 0 ] && grep -qF "PTY_IS_REAL_1" <<<"$out"; then
    ok "live-runner tmux tab: real PTY active and output captured"
  else
    fail "live-runner tmux tab: rc=$rc out=$out"
  fi

  # Second tab run reuses the exact same live:verify window (no tab spam)
  out="$("$LIVE" run --tmux-socket "$TMUX_SOCK" --name verify --mode tab -- echo "REUSED_TAB_2")"
  rc=$?
  win_count="$(tmux -L "$TMUX_SOCK" list-windows -t test-sess -F '#{window_name}' | grep -cxF 'live:verify')"
  if [ "$rc" -eq 0 ] && [ "$win_count" -eq 1 ] && grep -qF "REUSED_TAB_2" <<<"$out"; then
    ok "live-runner tmux tab: reuses single live:verify window (count=1)"
  else
    fail "live-runner tmux tab reuse: rc=$rc win_count=$win_count"
  fi

  # Pane mode: splits, captures output, propagates exit code, and closes cleanly with --hold 0
  set +e
  out="$("$LIVE" run --tmux-socket "$TMUX_SOCK" --name split1 --mode pane --hold 0 --hold-on-fail 0 -- bash -c 'echo PANE_FAIL_TEST; exit 3')"
  rc=$?
  set -e
  if [ "$rc" -eq 3 ] && grep -qF "PANE_FAIL_TEST" <<<"$out"; then
    ok "live-runner tmux pane: splits, captures output, propagates exit 3, auto-closes"
  else
    fail "live-runner tmux pane: rc=$rc out=$out"
  fi

  # Close subcommand cleans up the reusable tab
  "$LIVE" close --tmux-socket "$TMUX_SOCK" --name verify
  if ! tmux -L "$TMUX_SOCK" list-windows -t test-sess -F '#{window_name}' | grep -qxF 'live:verify'; then
    ok "live-runner close: removes live:verify window"
  else
    fail "live-runner close: live:verify window still present"
  fi

  # Interactive daemon/TUI mode: start -> wait-pattern -> keys -> wait-for -> snapshot -> stop
  INTERACT="$WORK/interact.sh"
  cat >"$INTERACT" <<'EOF'
#!/usr/bin/env bash
echo "READY_PROMPT"
read -r line
echo "GOT_INPUT:${line}"
sleep 30
EOF
  chmod 0755 "$INTERACT"

  if "$LIVE" start --tmux-socket "$TMUX_SOCK" --name tui --wait-pattern "READY_PROMPT" --wait-timeout 5 -- "$INTERACT" >/dev/null \
     && "$LIVE" keys --tmux-socket "$TMUX_SOCK" --name tui "hello-live" Enter \
     && snap="$("$LIVE" wait-for --tmux-socket "$TMUX_SOCK" --name tui --timeout 5 "GOT_INPUT:hello-live")" \
     && grep -qF "GOT_INPUT:hello-live" <<<"$snap" \
     && "$LIVE" stop --tmux-socket "$TMUX_SOCK" --name tui; then
    ok "live-runner interactive mode: start/keys/wait-for/snapshot/stop verified"
  else
    fail "live-runner interactive mode failed"
  fi
else
  ok "tmux not installed — skipped tmux live-runner tests"
fi

# --- 3. run-gate.sh end-to-end on clean & failing fixtures + artifact cleanup ---
CLEAN="$WORK/clean-shell"
mkdir -p "$CLEAN/scripts" "$CLEAN/tests" "$CLEAN/__pycache__"
printf '#!/usr/bin/env bash\nset -euo pipefail\necho ok\n' >"$CLEAN/scripts/hello.sh"
printf '#!/usr/bin/env bash\nset -euo pipefail\nbash scripts/hello.sh >/dev/null\n' >"$CLEAN/tests/test-hello.sh"
printf 'junk' >"$CLEAN/__pycache__/stale.pyc"

out="$("$GATE" --live off "$CLEAN")"
rc=$?
if [ "$rc" -eq 0 ] && grep -qF "OVERALL: PASS" <<<"$out" && [ ! -d "$CLEAN/__pycache__" ]; then
  ok "run-gate clean shell fixture: PASS + cleaned __pycache__"
else
  fail "run-gate clean fixture: rc=$rc out=$out"
fi

DIRTY="$WORK/dirty-hygiene"
mkdir -p "$DIRTY/scripts"
printf '#!/usr/bin/env bash\necho ok\n' >"$DIRTY/scripts/ok.sh"
printf 'LEAK="%s%s"\n' 'AKIA' 'IOSFODNN7EXAMPLE' >"$DIRTY/secret.txt"
set +e
out="$("$GATE" --live off "$DIRTY")"
rc=$?
set -e
if [ "$rc" -ne 0 ] && grep -qF "OVERALL: FAIL" <<<"$out" && grep -qF "HG101" <<<"$out"; then
  ok "run-gate dirty fixture: FAIL catches HG101 hygiene violation"
else
  fail "run-gate dirty fixture: rc=$rc out=$out"
fi

echo
echo "live-and-gate: $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
